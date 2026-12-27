"""Helmfile release listing, drift detection and apply."""

from __future__ import annotations

import json
import logging
from dataclasses import dataclass
from enum import Enum

from ..exceptions import DeployError
from .process import run_process

logger = logging.getLogger("svc.controllers.helmfile")

# `helmfile diff --detailed-exitcode` exits 2 when the release has changes.
_DIFF_CHANGES_EXIT_CODE = 2


@dataclass(frozen=True)
class HelmRelease:
    name: str
    namespace: str


class Drift(Enum):
    NONE = "none"
    CHANGED = "changed"
    UNKNOWN = "unknown"


@dataclass(frozen=True)
class DriftResult:
    drift: Drift
    detail: str = ""


def parse_releases(listing: str) -> list[HelmRelease]:
    """Enabled releases in the output of `helmfile list --output json`."""
    return [
        HelmRelease(name=item["name"], namespace=item["namespace"])
        for item in json.loads(listing)
        if item.get("enabled", True)
    ]


class HelmfileController:
    """Runs helmfile against the repo's k8s/helmfile.yaml."""

    def __init__(self, helmfile_path: str, kubeconfig: str, dry_run: bool = False):
        self.helmfile_path = helmfile_path
        self.env = {"KUBECONFIG": kubeconfig}
        self.dry_run = dry_run

    def _args(self, release: str | None, *args: str) -> list[str]:
        selector = ["--selector", f"name={release}"] if release is not None else []
        return ["helmfile", "--file", self.helmfile_path, *selector, *args]

    async def releases(self) -> list[HelmRelease]:
        """All releases defined in the helmfile."""
        result = await run_process(self._args(None, "list", "--output", "json"), env=self.env)
        if not result.ok:
            raise DeployError(result.error_message("helmfile list failed"))
        return parse_releases(result.stdout)

    async def drift(self, release: str) -> DriftResult:
        """
        Whether the cluster differs from the repo for one release.

        Chart dependencies are not rebuilt (`--skip-deps`), so concurrent diffs do
        not race on charts/ and a read-only check never writes into the repo.
        """
        result = await run_process(
            self._args(release, "diff", "--skip-deps", "--detailed-exitcode"), env=self.env
        )
        match result.returncode:
            case 0:
                return DriftResult(Drift.NONE)
            case code if code == _DIFF_CHANGES_EXIT_CODE:
                return DriftResult(Drift.CHANGED, "repo config differs from the cluster")
            case _:
                return DriftResult(Drift.UNKNOWN, result.error_message("helmfile diff failed"))

    async def apply(self, release: str) -> None:
        """Diff and sync one release; helmfile prints the diff it applies."""
        args = self._args(release, "apply")
        if self.dry_run:
            logger.info("[DRY RUN] Would run: %s", " ".join(args))
            return
        logger.info("Applying helmfile release %s", release)
        result = await run_process(args, capture=False, env=self.env)
        if not result.ok:
            message = f"helmfile apply failed for {release}"
            raise DeployError(message)
