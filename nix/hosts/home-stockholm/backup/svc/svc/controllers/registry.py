"""Registry digest lookups via crane."""

from __future__ import annotations

import platform

from .process import run_process

_ARCHES = {"x86_64": "amd64", "amd64": "amd64", "aarch64": "arm64", "arm64": "arm64"}


def host_platform() -> str:
    """Platform string crane understands, e.g. linux/amd64."""
    machine = platform.machine().lower()
    return f"linux/{_ARCHES.get(machine, machine)}"


def image_repository(image: str) -> str:
    """Strip the tag or digest from an image reference."""
    name = image.split("@", 1)[0]
    last = name.rsplit("/", 1)[-1]
    if ":" in last:
        name = name.rsplit(":", 1)[0]
    return name


class RegistryController:
    """
    Reads image digests from registries.

    `crane digest` uses a HEAD request, which does not count against Docker Hub's
    anonymous pull limit; only the platform fallback below issues GETs.
    """

    def __init__(self) -> None:
        self.platform = host_platform()

    async def digest(self, image: str) -> str | None:
        """Digest the tag currently points at (index digest for multi-arch images)."""
        result = await run_process(["crane", "digest", image])
        return result.stdout.strip() if result.ok else None

    async def same_platform_image(self, image: str, running_digest: str) -> bool:
        """True when only the multi-arch index changed, not the image for this host."""
        running = f"{image_repository(image)}@{running_digest}"
        current = await run_process(["crane", "digest", "--platform", self.platform, image])
        previous = await run_process(["crane", "digest", "--platform", self.platform, running])
        return current.ok and previous.ok and current.stdout.strip() == previous.stdout.strip()
