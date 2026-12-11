"""Bring services up to date: rebuild, import, apply config, restart."""

from __future__ import annotations

import logging
from dataclasses import dataclass, field
from typing import TYPE_CHECKING

from ..exceptions import SvcError
from .deploy import (
    DeploymentRef,
    IssueKind,
    LocalImage,
    ServiceInspector,
    ServiceStatus,
    deployments_using,
)

if TYPE_CHECKING:
    from ..controllers.docker import DockerController
    from ..controllers.helmfile import HelmfileController
    from ..controllers.kubernetes import KubernetesController

logger = logging.getLogger("svc.core.upgrade")
# One record per change made to the cluster; the upgrade command sends it to journald.
AUDIT_LOGGER = "svc.audit"
audit = logging.getLogger(AUDIT_LOGGER)


@dataclass
class UpgradeResult:
    service: str
    actions: list[str] = field(default_factory=list[str])
    # Checks that failed, e.g. an unreachable git remote: the service may be outdated.
    errors: list[str] = field(default_factory=list[str])

    def record(self, action: str) -> None:
        self.actions.append(action)
        audit.info("%s: %s", self.service, action)


@dataclass
class UpgradeReport:
    """What an upgrade did, including when it stopped part-way."""

    results: list[UpgradeResult]
    # Deployments left unhealthy that the upgrade did not restart.
    warnings: list[str] = field(default_factory=list[str])
    # The error that stopped the upgrade; `results` holds what was done before it.
    failure: SvcError | None = None


@dataclass(frozen=True)
class UpgradeOptions:
    # Rebuild local images even when their source is unchanged, to pick up new
    # base images and anything fetched at build time.
    force_build: bool
    # Apply helmfile config drift.
    sync: bool


@dataclass(frozen=True)
class Restart:
    target: DeploymentRef
    result: UpgradeResult


class Upgrader:
    def __init__(
        self,
        inspector: ServiceInspector,
        docker: DockerController,
        helmfile: HelmfileController,
        kubernetes: KubernetesController,
    ):
        self.inspector = inspector
        self.docker = docker
        self.helmfile = helmfile
        self.kubernetes = kubernetes

    async def upgrade(self, names: list[str], options: UpgradeOptions) -> UpgradeReport:
        statuses = await self.inspector.inspect(names, config=options.sync)
        results = {
            status.name: UpgradeResult(status.name, errors=status.details(IssueKind.UNKNOWN))
            for status in statuses
        }
        report = UpgradeReport(list(results.values()))
        for result in report.results:
            for error in result.errors:
                audit.warning("%s: %s", result.service, error)

        try:
            restarts = await self._build_images(statuses, options, results)
            if options.sync:
                await self._apply_config(statuses, results)
            await self._restart_stale(names, results, restarts, report)
        except SvcError as error:
            audit.error("upgrade failed: %s", error)
            report.failure = error
        return report

    async def _build_images(
        self,
        statuses: list[ServiceStatus],
        options: UpgradeOptions,
        results: dict[str, UpgradeResult],
    ) -> list[Restart]:
        """
        Build and import outdated local images.

        Returns the restarts a dry run should plan for: it builds nothing, so the
        re-check in `_restart_stale` cannot see which pods a build would leave stale.
        """
        planned: list[Restart] = []
        # Sequential: build output streams to the terminal, and sudo may prompt.
        for status in statuses:
            image = self.inspector.catalog.local_image(status.name)
            if image is None:
                continue
            result = results[status.name]
            build = options.force_build or status.has(IssueKind.REBUILD)
            if build:
                revision = await self.inspector.source_revision(image) or "unknown"
                await self.docker.build(image.image, image.source, revision)
                result.record(f"built {image.image} at {revision.removeprefix('sha256:')[:12]}")
                if self.docker.dry_run:
                    planned += await self._users(image, result)
            if build or status.has(IssueKind.REDEPLOY):
                await self.docker.import_into_k3s(image.image)
                result.record("imported into k3s")
        return planned

    async def _users(self, image: LocalImage, result: UpgradeResult) -> list[Restart]:
        deployments = await self.kubernetes.list_deployments()
        return [
            Restart(DeploymentRef(d.namespace, d.name), result)
            for d in deployments_using(image, deployments)
        ]

    async def _apply_config(
        self, statuses: list[ServiceStatus], results: dict[str, UpgradeResult]
    ) -> None:
        for status in statuses:
            if not status.has(IssueKind.CONFIG):
                continue
            await self.helmfile.apply(status.name)
            results[status.name].record("applied helmfile config")
            release = self.inspector.catalog.release(status.name)
            if release is None:
                continue
            for deployment in await self.kubernetes.list_deployments():
                if deployment.release == release.name and deployment.namespace == release.namespace:
                    await self.kubernetes.wait_for_rollout(deployment.namespace, deployment.name)

    async def _restart_stale(
        self,
        names: list[str],
        results: dict[str, UpgradeResult],
        restarts: list[Restart],
        report: UpgradeReport,
    ) -> None:
        # Re-check against the cluster as it is now: imported images, applied
        # config and rollouts that already replaced pods change what is stale.
        statuses = await self.inspector.inspect(names, config=False)
        for status in statuses:
            for issue in status.issues:
                target = issue.target
                if (
                    issue.kind is IssueKind.REDEPLOY
                    and target is not None
                    and all(target != queued.target for queued in restarts)
                ):
                    restarts.append(Restart(target, results[status.name]))

        # A restarted service that stays unhealthy fails its rollout wait below.
        restarted = {restart.result.service for restart in restarts}
        for status in statuses:
            if status.name not in restarted:
                report.warnings += status.details(IssueKind.UNHEALTHY)

        for restart in restarts:
            await self.kubernetes.rollout_restart(restart.target.namespace, restart.target.name)
        for restart in restarts:
            await self.kubernetes.wait_for_rollout(restart.target.namespace, restart.target.name)
            restart.result.record(f"restarted {restart.target}")
