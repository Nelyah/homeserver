"""Kubernetes controller with async kubectl support."""

from __future__ import annotations

import asyncio
import json
import logging
import shutil
from dataclasses import dataclass
from pathlib import Path
from typing import Any, cast

from ..exceptions import KubernetesError

logger = logging.getLogger("svc.controllers.kubernetes")

_NON_TERMINAL_POD_FIELD_SELECTOR = "status.phase!=Succeeded,status.phase!=Failed"
_TERMINAL_POD_PHASES = frozenset({"Succeeded", "Failed"})


@dataclass
class DeploymentScale:
    """Original replica count for a Kubernetes deployment."""

    namespace: str
    name: str
    replicas: int


_RELEASE_ANNOTATION = "meta.helm.sh/release-name"
_REFRESH_OPT_OUT_LABEL = "homeserver.nelyah.eu/image-refresh"


@dataclass(frozen=True)
class ContainerImage:
    """A container's image as the Deployment specifies it."""

    container: str
    image: str


@dataclass(frozen=True)
class RunningContainer:
    """A container in one of the Deployment's live pods."""

    pod: str
    container: str
    image_id: str
    waiting_reason: str


@dataclass
class Deployment:
    """A Deployment joined with its live pods."""

    namespace: str
    name: str
    release: str | None
    refresh_opt_out: bool
    replicas: int
    ready_replicas: int
    updated_replicas: int
    images: list[ContainerImage]
    running: list[RunningContainer]

    def running_image_ids(self, container: str) -> list[str]:
        return [c.image_id for c in self.running if c.container == container and c.image_id]


@dataclass
class KubernetesCommandResult:
    """Result of a kubectl command."""

    returncode: int
    stdout: str = ""
    stderr: str = ""


class KubernetesController:
    """Controls Kubernetes operations needed for backup orchestration."""

    def __init__(
        self,
        kubectl_bin: str = "/run/current-system/sw/bin/kubectl",
        kubeconfig: str = "/etc/rancher/k3s/k3s.yaml",
        dry_run: bool = False,
    ):
        self.kubectl = kubectl_bin
        if not Path(self.kubectl).exists():
            found = shutil.which("kubectl")
            if found is not None:
                self.kubectl = found
        self.kubeconfig = kubeconfig
        self.dry_run = dry_run

    async def _run(
        self,
        args: list[str],
        *,
        capture_output: bool = True,
        allow_dry_run: bool = False,
    ) -> KubernetesCommandResult:
        """Run kubectl asynchronously."""
        kubectl_exists = await asyncio.to_thread(Path(self.kubectl).exists)
        if not kubectl_exists:
            message = "kubectl not found"
            raise KubernetesError(message)

        cmd = [self.kubectl, "--kubeconfig", self.kubeconfig, *args]
        logger.debug("Running: %s", " ".join(cmd))

        if self.dry_run and not allow_dry_run:
            logger.info("[DRY RUN] Would run: kubectl %s", " ".join(args))
            return KubernetesCommandResult(returncode=0)

        proc = await asyncio.create_subprocess_exec(
            *cmd,
            stdout=asyncio.subprocess.PIPE if capture_output else None,
            stderr=asyncio.subprocess.PIPE if capture_output else None,
        )
        stdout_bytes, stderr_bytes = await proc.communicate()
        return KubernetesCommandResult(
            returncode=proc.returncode or 0,
            stdout=stdout_bytes.decode() if stdout_bytes else "",
            stderr=stderr_bytes.decode() if stderr_bytes else "",
        )

    async def _get_json(self, args: list[str]) -> dict[str, Any]:
        """Run kubectl and parse a JSON object response."""
        result = await self._run([*args, "-o", "json"], allow_dry_run=True)
        if result.returncode != 0:
            message = result.stderr.strip() or f"kubectl {' '.join(args)} failed"
            raise KubernetesError(message)

        try:
            raw = json.loads(result.stdout)
        except json.JSONDecodeError as error:
            message = f"Invalid JSON from kubectl {' '.join(args)}"
            raise KubernetesError(message) from error

        if not isinstance(raw, dict):
            message = f"Expected JSON object from kubectl {' '.join(args)}"
            raise KubernetesError(message)
        return cast("dict[str, Any]", raw)

    async def deployment_replicas(self, namespace: str, deployment: str) -> int:
        """Get the desired replica count for a deployment."""
        obj = await self._get_json(["-n", namespace, "get", "deployment", deployment])
        spec = _dict_field(obj, "spec")
        replicas = spec.get("replicas", 1)
        return replicas if isinstance(replicas, int) else 1

    async def deployment_scale(self, namespace: str, deployment: str) -> DeploymentScale:
        """Capture the current scale for a deployment."""
        replicas = await self.deployment_replicas(namespace, deployment)
        return DeploymentScale(namespace=namespace, name=deployment, replicas=replicas)

    async def scale_deployment(self, scale: DeploymentScale, replicas: int) -> None:
        """Scale a deployment to the requested replica count."""
        logger.info("Scaling deployment/%s in %s to %s...", scale.name, scale.namespace, replicas)
        result = await self._run(
            [
                "-n",
                scale.namespace,
                "scale",
                f"deployment/{scale.name}",
                f"--replicas={replicas}",
            ],
            capture_output=True,
        )
        if result.returncode != 0:
            message = result.stderr.strip() or f"Failed to scale deployment/{scale.name}"
            raise KubernetesError(message)

    async def wait_for_deployment_replicas(
        self,
        namespace: str,
        deployment: str,
        replicas: int,
        timeout_seconds: int = 180,
    ) -> None:
        """Wait until a deployment reaches the requested replica count."""
        if self.dry_run:
            logger.info(
                "[DRY RUN] Would wait for deployment/%s in %s to reach %s replicas",
                deployment,
                namespace,
                replicas,
            )
            return

        result = await self._run(
            [
                "-n",
                namespace,
                "rollout",
                "status",
                f"deployment/{deployment}",
                f"--timeout={timeout_seconds}s",
            ],
            capture_output=True,
        )
        if result.returncode != 0:
            message = result.stderr.strip() or f"Timed out waiting for deployment/{deployment}"
            raise KubernetesError(message)

        if replicas == 0:
            await self._wait_for_no_deployment_pods(namespace, deployment, timeout_seconds)

    async def list_deployments(self) -> list[Deployment]:
        """All Deployments with the containers of their live (non-deleting) pods."""
        deployments_obj, pods_obj = await asyncio.gather(
            self._get_json(["get", "deployments", "--all-namespaces"]),
            self._get_json(["get", "pods", "--all-namespaces"]),
        )
        deployments = [_parse_deployment(item) for item in _items(deployments_obj)]
        by_key = {(d.namespace, d.name): d for d in deployments}
        for pod in _items(pods_obj):
            owner = _pod_deployment(pod)
            if owner is not None and owner in by_key:
                by_key[owner].running.extend(_running_containers(pod))
        return deployments

    async def rollout_restart(self, namespace: str, deployment: str) -> None:
        """Restart a Deployment's pods so they pick up the current image."""
        logger.info("Restarting deployment/%s in %s", deployment, namespace)
        result = await self._run(
            ["-n", namespace, "rollout", "restart", f"deployment/{deployment}"]
        )
        if result.returncode != 0:
            message = result.stderr.strip() or f"Failed to restart deployment/{deployment}"
            raise KubernetesError(message)

    async def wait_for_rollout(
        self, namespace: str, deployment: str, timeout_seconds: int = 300
    ) -> None:
        """Wait until a Deployment's rollout has finished."""
        if self.dry_run:
            return
        result = await self._run(
            [
                "-n",
                namespace,
                "rollout",
                "status",
                f"deployment/{deployment}",
                f"--timeout={timeout_seconds}s",
            ]
        )
        if result.returncode != 0:
            message = result.stderr.strip() or f"Timed out waiting for deployment/{deployment}"
            raise KubernetesError(message)

    async def pvc_filesystem_path(self, namespace: str, pvc: str) -> str:
        """Resolve a PVC to its backing host filesystem path for local PV backends."""
        pvc_obj = await self._get_json(["-n", namespace, "get", "pvc", pvc])
        pvc_spec = _dict_field(pvc_obj, "spec")
        volume_name = pvc_spec.get("volumeName")
        if not isinstance(volume_name, str) or not volume_name:
            message = f"PVC {namespace}/{pvc} is not bound to a PV"
            raise KubernetesError(message)

        pv_obj = await self._get_json(["get", "pv", volume_name])
        pv_spec = _dict_field(pv_obj, "spec")
        path = _nested_string(pv_spec, "hostPath", "path") or _nested_string(
            pv_spec, "local", "path"
        )
        if path is None:
            message = (
                f"PV {volume_name} for PVC {namespace}/{pvc} is not backed by "
                "spec.hostPath.path or spec.local.path"
            )
            raise KubernetesError(message)

        return path

    async def _wait_for_no_deployment_pods(
        self,
        namespace: str,
        deployment: str,
        timeout_seconds: int,
    ) -> None:
        """Wait until no pods remain for a deployment selector."""
        selector = await self._deployment_selector(namespace, deployment)
        result = await self._run(
            [
                "-n",
                namespace,
                "wait",
                "--for=delete",
                "pod",
                "-l",
                selector,
                "--field-selector",
                _NON_TERMINAL_POD_FIELD_SELECTOR,
                f"--timeout={timeout_seconds}s",
            ],
            capture_output=True,
        )
        if result.returncode not in {0, 1}:
            message = result.stderr.strip() or f"Timed out waiting for pods of {deployment}"
            raise KubernetesError(message)

        pods = await self._get_json(["-n", namespace, "get", "pods", "-l", selector])
        remaining = _non_terminal_pod_summaries(pods)
        if remaining:
            details = ", ".join(remaining)
            message = (
                f"Non-terminal pods for deployment/{deployment} still exist "
                f"after scale-down: {details}"
            )
            raise KubernetesError(message)

    async def _deployment_selector(self, namespace: str, deployment: str) -> str:
        """Return a comma-separated matchLabels selector for a deployment."""
        obj = await self._get_json(["-n", namespace, "get", "deployment", deployment])
        spec = _dict_field(obj, "spec")
        selector = _dict_field(spec, "selector")
        match_labels = _dict_field(selector, "matchLabels")
        if not match_labels:
            message = f"Deployment {namespace}/{deployment} has no matchLabels selector"
            raise KubernetesError(message)

        parts: list[str] = []
        for key, value in sorted(match_labels.items()):
            if not isinstance(value, str):
                message = (
                    f"Deployment {namespace}/{deployment} selector label {key} is not a string"
                )
                raise KubernetesError(message)
            parts.append(f"{key}={value}")
        return ",".join(parts)


def _items(obj: dict[str, Any]) -> list[dict[str, Any]]:
    """Object entries of a kubectl list response."""
    raw = obj.get("items")
    if not isinstance(raw, list):
        return []
    return [cast("dict[str, Any]", i) for i in cast("list[Any]", raw) if isinstance(i, dict)]


def _list_field(obj: dict[str, Any], key: str) -> list[dict[str, Any]]:
    return _items({"items": obj.get(key)})


def _str_field(obj: dict[str, Any], key: str) -> str:
    value = obj.get(key)
    return value if isinstance(value, str) else ""


def _int_field(obj: dict[str, Any], key: str, default: int = 0) -> int:
    value = obj.get(key)
    return value if isinstance(value, int) else default


def _parse_deployment(item: dict[str, Any]) -> Deployment:
    metadata = _dict_field(item, "metadata")
    spec = _dict_field(item, "spec")
    status = _dict_field(item, "status")
    pod_spec = _dict_field(_dict_field(spec, "template"), "spec")
    annotations = _dict_field(metadata, "annotations")
    labels = _dict_field(metadata, "labels")
    return Deployment(
        namespace=_str_field(metadata, "namespace"),
        name=_str_field(metadata, "name"),
        release=_str_field(annotations, _RELEASE_ANNOTATION) or None,
        refresh_opt_out=labels.get(_REFRESH_OPT_OUT_LABEL) == "false",
        replicas=_int_field(spec, "replicas", 1),
        ready_replicas=_int_field(status, "readyReplicas"),
        updated_replicas=_int_field(status, "updatedReplicas"),
        images=[
            ContainerImage(container=_str_field(c, "name"), image=_str_field(c, "image"))
            for c in _list_field(pod_spec, "containers")
        ],
        running=[],
    )


def _pod_deployment(pod: dict[str, Any]) -> tuple[str, str] | None:
    """(namespace, deployment) owning a live pod, via its ReplicaSet's name."""
    metadata = _dict_field(pod, "metadata")
    if metadata.get("deletionTimestamp"):
        return None
    template_hash = _str_field(_dict_field(metadata, "labels"), "pod-template-hash")
    for owner in _list_field(metadata, "ownerReferences"):
        name = _str_field(owner, "name")
        suffix = f"-{template_hash}"
        if _str_field(owner, "kind") == "ReplicaSet" and template_hash and name.endswith(suffix):
            return _str_field(metadata, "namespace"), name.removesuffix(suffix)
    return None


def _running_containers(pod: dict[str, Any]) -> list[RunningContainer]:
    pod_name = _str_field(_dict_field(pod, "metadata"), "name")
    return [
        RunningContainer(
            pod=pod_name,
            container=_str_field(status, "name"),
            image_id=_str_field(status, "imageID"),
            waiting_reason=_str_field(
                _dict_field(_dict_field(status, "state"), "waiting"), "reason"
            ),
        )
        for status in _list_field(_dict_field(pod, "status"), "containerStatuses")
    ]


def _dict_field(obj: dict[str, Any], key: str) -> dict[str, Any]:
    """Return a nested dictionary field or an empty dictionary."""
    value = obj.get(key)
    return cast("dict[str, Any]", value) if isinstance(value, dict) else {}


def _nested_string(obj: dict[str, Any], first: str, second: str) -> str | None:
    """Return obj[first][second] when it is a string."""
    raw_nested = obj.get(first)
    if not isinstance(raw_nested, dict):
        return None
    nested = cast("dict[str, Any]", raw_nested)
    value = nested.get(second)
    return value if isinstance(value, str) else None


def _non_terminal_pod_summaries(obj: dict[str, Any]) -> list[str]:
    """Return names and API phases for pods that may still be active."""
    raw_items = obj.get("items")
    if not isinstance(raw_items, list):
        return ["<invalid pod list> (Unknown)"]

    summaries: list[str] = []
    for raw_item in cast("list[Any]", raw_items):
        if not isinstance(raw_item, dict):
            summaries.append("<invalid pod> (Unknown)")
            continue

        item = cast("dict[str, Any]", raw_item)
        metadata = _dict_field(item, "metadata")
        status = _dict_field(item, "status")

        raw_name = metadata.get("name")
        name = raw_name if isinstance(raw_name, str) and raw_name else "<unknown>"
        raw_phase = status.get("phase")
        phase = raw_phase if isinstance(raw_phase, str) and raw_phase else "Unknown"

        if phase not in _TERMINAL_POD_PHASES:
            summaries.append(f"{name} ({phase})")

    return summaries
