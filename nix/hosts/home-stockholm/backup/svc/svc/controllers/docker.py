"""Docker image builds and their import into k3s containerd."""

from __future__ import annotations

import json
import logging
import os
import tempfile
from pathlib import Path
from typing import Any, cast

from ..exceptions import DockerError
from .process import run_process

logger = logging.getLogger("svc.controllers.docker")

SOURCE_REVISION_LABEL = "eu.nelyah.homeserver.source-revision"


class DockerImage:
    """A locally built image as Docker reports it."""

    def __init__(self, image_id: str, labels: dict[str, str]):
        self.image_id = image_id
        self.source_revision = labels.get(SOURCE_REVISION_LABEL)


class DockerController:
    """Builds local images and imports them into k3s."""

    def __init__(self, dry_run: bool = False):
        self.dry_run = dry_run

    async def inspect(self, image: str) -> DockerImage | None:
        """Return the local image, or None when it was never built."""
        result = await run_process(["docker", "image", "inspect", "--format", "{{json .}}", image])
        if not result.ok:
            if "no such image" in result.stderr.lower():
                return None
            raise DockerError(result.error_message(f"docker image inspect failed for {image}"))
        raw = cast("dict[str, Any]", json.loads(result.stdout))
        config = cast("dict[str, Any]", raw.get("Config") or {})
        labels = cast("dict[str, str]", config.get("Labels") or {})
        return DockerImage(image_id=str(raw["Id"]), labels=labels)

    async def build(self, image: str, context: str, source_revision: str) -> None:
        """Build with fresh base images, recording the source revision as a label."""
        args = [
            "docker",
            "build",
            "--pull",
            "--label",
            f"{SOURCE_REVISION_LABEL}={source_revision}",
            "--tag",
            image,
            context,
        ]
        if self.dry_run:
            logger.info("[DRY RUN] Would run: %s", " ".join(args))
            return
        logger.info("Building %s from %s", image, context)
        result = await run_process(args, capture=False)
        if not result.ok:
            message = f"docker build failed for {image}"
            raise DockerError(message)

    async def import_into_k3s(self, image: str) -> None:
        """Copy the image from Docker into k3s containerd (sudo unless root)."""
        ctr = ["k3s", "ctr", "images", "import"]
        if os.geteuid() != 0:
            ctr = ["sudo", *ctr]
        if self.dry_run:
            logger.info("[DRY RUN] Would import %s into k3s with: %s", image, " ".join(ctr))
            return

        logger.info("Importing %s into k3s", image)
        with tempfile.TemporaryDirectory(prefix="svc-image-") as tmp:
            archive = str(Path(tmp) / "image.tar")
            saved = await run_process(["docker", "save", "--output", archive, image])
            if not saved.ok:
                raise DockerError(saved.error_message(f"docker save failed for {image}"))
            # Not captured, so sudo can prompt for a password.
            imported = await run_process([*ctr, archive], capture=False)
            if not imported.ok:
                message = f"k3s image import failed for {image}"
                raise DockerError(message)
