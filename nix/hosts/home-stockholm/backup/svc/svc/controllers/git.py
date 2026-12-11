"""Remote git lookups."""

from __future__ import annotations

import re

from .process import run_process

_COMMIT = re.compile(r"[0-9a-f]{40}")


class GitController:
    async def remote_revision(self, url: str, ref: str) -> str | None:
        """Commit a remote ref points at, or None when it cannot be resolved."""
        if _COMMIT.fullmatch(ref):
            return ref
        result = await run_process(["git", "ls-remote", url, ref])
        if not result.ok:
            return None
        lines = result.stdout.split()
        return lines[0] if lines else None
