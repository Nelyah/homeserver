"""Tests for service status checks."""

# ruff: noqa: PT009, PT027

import asyncio
import logging
import tempfile
import unittest
from pathlib import Path

from svc.cli.command.upgrade import audit_to_journal
from svc.controllers.docker import SOURCE_REVISION_LABEL, DockerImage
from svc.controllers.git import GitController
from svc.controllers.helmfile import HelmRelease, parse_releases
from svc.controllers.kubernetes import (
    ContainerImage,
    Deployment,
    RunningContainer,
    _pod_deployment,
)
from svc.controllers.registry import image_repository
from svc.core.deploy import (
    Issue,
    IssueKind,
    LocalImage,
    ServiceCatalog,
    ServiceStatus,
    SourceKind,
    _check_health,
    _check_local_deployed,
    context_hash,
    discover_local_images,
    split_git_source,
)
from svc.core.upgrade import AUDIT_LOGGER, UpgradeOptions, Upgrader, UpgradeResult
from svc.exceptions import ConfigError, DeployError, ServiceNotFoundError


def _deployment(
    image: str, image_ids: list[str], *, ready: int = 1, waiting: str = ""
) -> Deployment:
    return Deployment(
        namespace="ns",
        name="app",
        release="app",
        refresh_opt_out=False,
        replicas=1,
        ready_replicas=ready,
        updated_replicas=1,
        images=[ContainerImage(container="app", image=image)],
        running=[
            RunningContainer(
                pod=f"app-{i}", container="app", image_id=image_id, waiting_reason=waiting
            )
            for i, image_id in enumerate(image_ids)
        ],
    )


class PodOwnerTests(unittest.TestCase):
    def _pod(self, owner: str, *, deleting: bool = False) -> dict[str, object]:
        metadata: dict[str, object] = {
            "namespace": "ns",
            "labels": {"pod-template-hash": "5d8f"},
            "ownerReferences": [{"kind": "ReplicaSet", "name": owner}],
        }
        if deleting:
            metadata["deletionTimestamp"] = "2026-11-08T00:00:00Z"
        return {"metadata": metadata}

    def test_maps_replicaset_to_deployment(self) -> None:
        self.assertEqual(_pod_deployment(self._pod("my-app-5d8f")), ("ns", "my-app"))

    def test_ignores_terminating_and_unowned_pods(self) -> None:
        self.assertIsNone(_pod_deployment(self._pod("my-app-5d8f", deleting=True)))
        self.assertIsNone(_pod_deployment(self._pod("other-replicaset")))


class LocalDeployedTests(unittest.TestCase):
    image = LocalImage("app", SourceKind.LOCAL, "/unused")
    built = DockerImage("sha256:new", {SOURCE_REVISION_LABEL: "rev"})

    def test_flags_pods_running_another_build(self) -> None:
        deployment = _deployment("homeserver/app:latest", ["sha256:old"])
        issues = _check_local_deployed(self.image, self.built, [deployment])
        self.assertEqual([i.kind for i in issues], [IssueKind.REDEPLOY])
        self.assertEqual(str(issues[0].target), "ns/app")

    def test_matches_docker_io_prefixed_image_and_current_build(self) -> None:
        deployment = _deployment("docker.io/homeserver/app:latest", ["sha256:new"])
        self.assertEqual(_check_local_deployed(self.image, self.built, [deployment]), [])

    def test_flags_pods_that_cannot_start_because_k3s_lacks_the_image(self) -> None:
        deployment = _deployment("homeserver/app:latest", [""], waiting="ErrImageNeverPull")
        issues = _check_local_deployed(self.image, self.built, [deployment])
        self.assertEqual([i.kind for i in issues], [IssueKind.REDEPLOY])

    def test_ignores_pods_still_starting(self) -> None:
        deployment = _deployment("homeserver/app:latest", [""], waiting="ContainerCreating")
        self.assertEqual(_check_local_deployed(self.image, self.built, [deployment]), [])

    def test_never_built_image_has_nothing_to_compare(self) -> None:
        deployment = _deployment("homeserver/app:latest", ["sha256:old"])
        self.assertEqual(_check_local_deployed(self.image, None, [deployment]), [])


class HealthTests(unittest.TestCase):
    def test_reports_missing_ready_replicas_with_reason(self) -> None:
        deployment = _deployment("img", [""], ready=0, waiting="CrashLoopBackOff")
        issues = _check_health(deployment)
        self.assertEqual(issues[0].kind, IssueKind.UNHEALTHY)
        self.assertIn("0/1 ready (CrashLoopBackOff)", issues[0].detail)

    def test_ready_deployment_is_healthy(self) -> None:
        self.assertEqual(_check_health(_deployment("img", ["sha256:a"])), [])


class SourceTests(unittest.TestCase):
    def test_split_git_source(self) -> None:
        self.assertEqual(
            split_git_source("https://git.example/repo.git#main:sub"),
            ("https://git.example/repo.git", "main"),
        )
        self.assertEqual(
            split_git_source("https://git.example/repo.git"),
            ("https://git.example/repo.git", "HEAD"),
        )

    def test_context_hash_changes_with_content(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            dockerfile = Path(tmp) / "Dockerfile"
            dockerfile.write_text("FROM alpine\n")
            before = context_hash(tmp)
            self.assertEqual(before, context_hash(tmp))
            dockerfile.write_text("FROM alpine:3\n")
            self.assertNotEqual(before, context_hash(tmp))

    def test_discovers_dockerfiles_and_image_sources(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            for name in ("caddy", "app", "nested"):
                (Path(tmp) / "k8s" / name).mkdir(parents=True)
            (Path(tmp) / "k8s" / "caddy" / "Dockerfile").write_text("FROM caddy\n")
            (Path(tmp) / "k8s" / "app" / "image-source").write_text(
                "https://git.example/app.git#main\n"
            )
            (Path(tmp) / "k8s" / "nested" / "Dockerfile.manual").write_text("FROM x\n")
            images = discover_local_images(tmp)
        self.assertEqual(
            [(i.service, i.kind, i.source) for i in images],
            [
                ("app", SourceKind.REMOTE, "https://git.example/app.git#main"),
                ("caddy", SourceKind.LOCAL, f"{tmp}/k8s/caddy"),
            ],
        )

    def test_rejects_a_service_with_both_dockerfile_and_image_source(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            service = Path(tmp) / "k8s" / "app"
            service.mkdir(parents=True)
            (service / "Dockerfile").write_text("FROM x\n")
            (service / "image-source").write_text("https://git.example/app.git\n")
            with self.assertRaises(ConfigError):
                discover_local_images(tmp)

    def test_commit_ref_is_its_own_revision(self) -> None:
        commit = "0123456789abcdef0123456789abcdef01234567"
        revision = asyncio.run(GitController().remote_revision("https://unused.invalid", commit))
        self.assertEqual(revision, commit)

    def test_parse_releases_skips_disabled(self) -> None:
        listing = (
            '[{"name": "app", "namespace": "app", "enabled": true},'
            ' {"name": "old", "namespace": "old", "enabled": false}]'
        )
        self.assertEqual(parse_releases(listing), [HelmRelease("app", "app")])

    def test_image_repository(self) -> None:
        self.assertEqual(image_repository("ghcr.io/org/app:1.2"), "ghcr.io/org/app")
        self.assertEqual(image_repository("localhost:5000/app@sha256:abc"), "localhost:5000/app")


class CatalogTests(unittest.TestCase):
    catalog = ServiceCatalog(
        releases=[HelmRelease("app", "app"), HelmRelease("tinyauth", "pocketid")],
        local_images=[LocalImage("image-refresh", SourceKind.LOCAL, "/unused")],
    )

    def test_all_expands_to_releases_and_local_images(self) -> None:
        self.assertEqual(self.catalog.resolve(["all"]), ["app", "image-refresh", "tinyauth"])

    def test_rejects_unknown_service(self) -> None:
        with self.assertRaises(ServiceNotFoundError):
            self.catalog.resolve(["app", "nope"])


class AuditTests(unittest.TestCase):
    def test_recorded_actions_go_to_the_audit_log(self) -> None:
        result = UpgradeResult("caddy")
        with self.assertLogs(AUDIT_LOGGER, level="INFO") as logs:
            result.record("imported into k3s")
        self.assertEqual(result.actions, ["imported into k3s"])
        self.assertEqual(logs.output, ["INFO:svc.audit:caddy: imported into k3s"])

    def test_dry_run_audit_goes_nowhere(self) -> None:
        audit = audit_to_journal(enabled=False)
        self.assertFalse(audit.propagate)
        self.assertTrue(all(isinstance(h, logging.NullHandler) for h in audit.handlers))


class _Inspector:
    """Reports config drift on `app` until it is re-checked."""

    catalog = ServiceCatalog(releases=[HelmRelease("app", "app")], local_images=[])

    async def inspect(self, names: list[str], *, config: bool = True) -> list[ServiceStatus]:
        issues = [Issue(IssueKind.CONFIG, "drift")] if config else []
        return [ServiceStatus(name, list(issues)) for name in names]


class _Docker:
    dry_run = False


class _Helmfile:
    def __init__(self, *, fail: bool):
        self.fail = fail

    async def apply(self, release: str) -> None:
        if self.fail:
            message = f"helmfile apply failed for {release}"
            raise DeployError(message)


class _Kubernetes:
    async def list_deployments(self) -> list[Deployment]:
        return []


class UpgraderTests(unittest.TestCase):
    def _upgrade(self, *, fail: bool):
        upgrader = Upgrader(_Inspector(), _Docker(), _Helmfile(fail=fail), _Kubernetes())  # ty: ignore[invalid-argument-type]
        return asyncio.run(upgrader.upgrade(["app"], UpgradeOptions(force_build=False, sync=True)))

    def test_reports_applied_config(self) -> None:
        report = self._upgrade(fail=False)
        self.assertIsNone(report.failure)
        self.assertEqual(report.results[0].actions, ["applied helmfile config"])

    def test_failure_is_reported_with_what_was_done(self) -> None:
        report = self._upgrade(fail=True)
        self.assertIsInstance(report.failure, DeployError)
        self.assertEqual([r.service for r in report.results], ["app"])
        self.assertEqual(report.results[0].actions, [])


if __name__ == "__main__":
    unittest.main()
