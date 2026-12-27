"""
Which Kubernetes services are outdated, and why.

A service is a helmfile release, a locally built image (k8s/<service>/Dockerfile or
k8s/<service>/image-source), or both when they share a name.
"""

from __future__ import annotations

import asyncio
import hashlib
from dataclasses import dataclass, field
from enum import Enum
from pathlib import Path
from typing import TYPE_CHECKING, TypeVar, override

from ..controllers.helmfile import Drift, HelmfileController, HelmRelease
from ..exceptions import ConfigError, DockerError, ServiceNotFoundError

if TYPE_CHECKING:
    from collections.abc import Awaitable

    from ..controllers.docker import DockerController, DockerImage
    from ..controllers.git import GitController
    from ..controllers.kubernetes import Deployment, KubernetesController, RunningContainer
    from ..controllers.registry import RegistryController

T = TypeVar("T")

ALL_SERVICES = "all"
_LOCAL_IMAGE_PREFIX = "homeserver/"
_MAX_CONCURRENT_CHECKS = 8
# Waiting reasons of a container whose image is not in k3s containerd.
_IMAGE_MISSING_REASONS = frozenset({"ErrImageNeverPull", "ErrImagePull", "ImagePullBackOff"})


class SourceKind(Enum):
    LOCAL = "local"  # build context in the repo
    REMOTE = "remote"  # docker build context URL, `<repo>#<ref>[:<dir>]`


@dataclass(frozen=True)
class LocalImage:
    service: str
    kind: SourceKind
    source: str

    @property
    def image(self) -> str:
        return f"{_LOCAL_IMAGE_PREFIX}{self.service}:latest"


class IssueKind(Enum):
    REBUILD = "needs rebuild"
    REDEPLOY = "needs redeploy"
    CONFIG = "config drift"
    UNHEALTHY = "unhealthy"
    UNKNOWN = "check failed"


@dataclass(frozen=True)
class DeploymentRef:
    namespace: str
    name: str

    @override
    def __str__(self) -> str:
        return f"{self.namespace}/{self.name}"


@dataclass(frozen=True)
class Issue:
    kind: IssueKind
    detail: str
    # Deployment to restart for REDEPLOY issues.
    target: DeploymentRef | None = None


@dataclass
class ServiceStatus:
    name: str
    issues: list[Issue] = field(default_factory=list[Issue])

    def has(self, kind: IssueKind) -> bool:
        return any(issue.kind is kind for issue in self.issues)

    def details(self, kind: IssueKind) -> list[str]:
        return [issue.detail for issue in self.issues if issue.kind is kind]


@dataclass(frozen=True)
class ServiceCatalog:
    releases: list[HelmRelease]
    local_images: list[LocalImage]

    @property
    def names(self) -> list[str]:
        return sorted({r.name for r in self.releases} | {i.service for i in self.local_images})

    def release(self, name: str) -> HelmRelease | None:
        return next((r for r in self.releases if r.name == name), None)

    def local_image(self, name: str) -> LocalImage | None:
        return next((i for i in self.local_images if i.service == name), None)

    def resolve(self, selection: list[str]) -> list[str]:
        """Expand `all` and reject unknown service names."""
        if ALL_SERVICES in selection:
            return self.names
        unknown = [name for name in selection if name not in self.names]
        if unknown:
            message = f"Unknown service(s): {', '.join(unknown)}. Known: {', '.join(self.names)}"
            raise ServiceNotFoundError(message)
        return list(dict.fromkeys(selection))


def discover_local_images(repo_root: str) -> list[LocalImage]:
    """Images built by svc: k8s/*/Dockerfile and k8s/*/image-source."""
    k8s = Path(repo_root) / "k8s"
    images = [
        LocalImage(path.parent.name, SourceKind.LOCAL, str(path.parent))
        for path in k8s.glob("*/Dockerfile")
    ]
    images += [
        LocalImage(path.parent.name, SourceKind.REMOTE, path.read_text().strip())
        for path in k8s.glob("*/image-source")
    ]
    services = [image.service for image in images]
    ambiguous = sorted({service for service in services if services.count(service) > 1})
    if ambiguous:
        message = f"Both Dockerfile and image-source in k8s/{ambiguous[0]}: keep one"
        raise ConfigError(message)
    return sorted(images, key=lambda image: image.service)


async def load_catalog(repo_root: str, helmfile: HelmfileController) -> ServiceCatalog:
    return ServiceCatalog(
        releases=await helmfile.releases(), local_images=discover_local_images(repo_root)
    )


def split_git_source(url: str) -> tuple[str, str]:
    """(repository, ref) of a docker git build context URL."""
    repository, _, fragment = url.partition("#")
    ref = fragment.split(":", 1)[0]
    return repository, ref or "HEAD"


def context_hash(directory: str) -> str:
    """Content hash of a build context, so uncommitted edits count as changes."""
    root = Path(directory)
    digest = hashlib.sha256()
    for path in sorted(p for p in root.rglob("*") if p.is_file()):
        digest.update(str(path.relative_to(root)).encode() + b"\0")
        digest.update(path.read_bytes() + b"\0")
    return f"sha256:{digest.hexdigest()}"


def short(revision: str | None) -> str:
    return revision.removeprefix("sha256:")[:12] if bool(revision) else "unknown"


def image_digest(image_id: str) -> str:
    """`sha256:...` part of a container status imageID."""
    return image_id.rsplit("@", 1)[-1]


def normalize_image(image: str) -> str:
    return image.removeprefix("docker.io/")


class ServiceInspector:
    """Runs the status checks; registry digests are cached for its lifetime."""

    def __init__(  # noqa: PLR0913, PLR0917 - one dependency per external tool
        self,
        catalog: ServiceCatalog,
        kubernetes: KubernetesController,
        docker: DockerController,
        registry: RegistryController,
        git: GitController,
        helmfile: HelmfileController,
    ):
        self.catalog = catalog
        self.kubernetes = kubernetes
        self.docker = docker
        self.registry = registry
        self.git = git
        self.helmfile = helmfile
        self._limit = asyncio.Semaphore(_MAX_CONCURRENT_CHECKS)
        self._digests: dict[str, asyncio.Task[str | None]] = {}

    async def inspect(self, names: list[str], *, config: bool = True) -> list[ServiceStatus]:
        """Status of each service; `config=False` skips the helmfile diff."""
        deployments = await self.kubernetes.list_deployments()
        return list(
            await asyncio.gather(*(self._inspect(name, deployments, config) for name in names))
        )

    async def source_revision(self, image: LocalImage) -> str | None:
        match image.kind:
            case SourceKind.LOCAL:
                return await asyncio.to_thread(context_hash, image.source)
            case SourceKind.REMOTE:
                return await self._limited(
                    self.git.remote_revision(*split_git_source(image.source))
                )

    async def _inspect(
        self, name: str, deployments: list[Deployment], config: bool
    ) -> ServiceStatus:
        status = ServiceStatus(name)
        image = self.catalog.local_image(name)
        if image is not None:
            status.issues += await self._check_local_image(image, deployments)

        release = self.catalog.release(name)
        if release is not None:
            owned = [
                d
                for d in deployments
                if d.release == release.name and d.namespace == release.namespace
            ]
            for deployment in owned:
                status.issues += _check_health(deployment)
            for issues in await asyncio.gather(*(self._check_registry(d) for d in owned)):
                status.issues += issues
            if config:
                status.issues += await self._check_config(release)
        return status

    async def _check_local_image(
        self, image: LocalImage, deployments: list[Deployment]
    ) -> list[Issue]:
        try:
            built = await self.docker.inspect(image.image)
        except DockerError as error:
            return [Issue(IssueKind.UNKNOWN, f"docker: {error}")]
        issues = await self._check_source(image, built)
        return issues + _check_local_deployed(image, built, deployments)

    async def _check_source(self, image: LocalImage, built: DockerImage | None) -> list[Issue]:
        if built is None:
            return [Issue(IssueKind.REBUILD, f"{image.image} was never built")]
        revision = await self.source_revision(image)
        if revision is None:
            return [Issue(IssueKind.UNKNOWN, f"cannot resolve {image.source}")]
        if built.source_revision != revision:
            detail = f"built from {short(built.source_revision)}, source is at {short(revision)}"
            return [Issue(IssueKind.REBUILD, detail)]
        return []

    async def _check_registry(self, deployment: Deployment) -> list[Issue]:
        """Mutable registry images whose tag now points at a different image."""
        if deployment.refresh_opt_out:
            return []
        ref = DeploymentRef(deployment.namespace, deployment.name)
        issues: list[Issue] = []
        for container in deployment.images:
            image = container.image
            if normalize_image(image).startswith(_LOCAL_IMAGE_PREFIX) or "@sha256:" in image:
                continue
            running = deployment.running_image_ids(container.container)
            if not running:
                continue
            remote = await self._digest(image)
            if remote is None:
                issues.append(Issue(IssueKind.UNKNOWN, f"cannot read registry digest of {image}"))
                continue
            stale = [image_digest(i) for i in running if image_digest(i) != remote]
            if stale and not await self._limited(
                self.registry.same_platform_image(image, stale[0])
            ):
                issues.append(Issue(IssueKind.REDEPLOY, f"{ref}: newer {image}", ref))
        return issues

    async def _check_config(self, release: HelmRelease) -> list[Issue]:
        result = await self._limited(self.helmfile.drift(release.name))
        match result.drift:
            case Drift.NONE:
                return []
            case Drift.CHANGED:
                return [Issue(IssueKind.CONFIG, result.detail)]
            case Drift.UNKNOWN:
                return [Issue(IssueKind.UNKNOWN, f"helmfile diff: {result.detail}")]

    def _digest(self, image: str) -> asyncio.Task[str | None]:
        """One registry lookup per image, shared by every Deployment using it."""
        if image not in self._digests:
            self._digests[image] = asyncio.ensure_future(self._limited(self.registry.digest(image)))
        return self._digests[image]

    async def _limited(self, awaitable: Awaitable[T]) -> T:
        async with self._limit:
            return await awaitable


def containers_using(image: LocalImage, deployment: Deployment) -> list[str]:
    """Names of the Deployment's containers that run the local image."""
    return [c.container for c in deployment.images if normalize_image(c.image) == image.image]


def deployments_using(image: LocalImage, deployments: list[Deployment]) -> list[Deployment]:
    return [d for d in deployments if containers_using(image, d)]


def _lacks_build(container: RunningContainer, built: DockerImage) -> bool:
    """The container runs another build, or cannot start because k3s lost the image."""
    if container.image_id:
        return image_digest(container.image_id) != built.image_id
    return container.waiting_reason in _IMAGE_MISSING_REASONS


def _check_local_deployed(
    image: LocalImage, built: DockerImage | None, deployments: list[Deployment]
) -> list[Issue]:
    """Deployments whose pods do not run the current build of the local image."""
    if built is None:
        return []
    issues: list[Issue] = []
    for deployment in deployments_using(image, deployments):
        ref = DeploymentRef(deployment.namespace, deployment.name)
        names = containers_using(image, deployment)
        if any(c.container in names and _lacks_build(c, built) for c in deployment.running):
            detail = f"{ref} does not run the {image.image} that was built"
            issues.append(Issue(IssueKind.REDEPLOY, detail, ref))
    return issues


def _check_health(deployment: Deployment) -> list[Issue]:
    replicas = deployment.replicas
    if replicas == 0 or (
        deployment.ready_replicas >= replicas and deployment.updated_replicas >= replicas
    ):
        return []
    reasons = sorted({c.waiting_reason for c in deployment.running if c.waiting_reason})
    detail = (
        f"{deployment.namespace}/{deployment.name}: {deployment.ready_replicas}/{replicas} ready"
    )
    if reasons:
        detail += f" ({', '.join(reasons)})"
    return [Issue(IssueKind.UNHEALTHY, detail)]
