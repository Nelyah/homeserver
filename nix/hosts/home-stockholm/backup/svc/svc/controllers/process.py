"""Minimal async subprocess runner shared by the deploy controllers."""

from __future__ import annotations

import asyncio
import logging
import os
from dataclasses import dataclass

logger = logging.getLogger("svc.controllers.process")


@dataclass(frozen=True)
class ProcessResult:
    """Exit code and captured output of a finished process."""

    returncode: int
    stdout: str = ""
    stderr: str = ""

    @property
    def ok(self) -> bool:
        return self.returncode == 0

    def error_message(self, fallback: str) -> str:
        """Last stderr line, which is where CLI tools put the actual error."""
        lines = self.stderr.strip().splitlines()
        return lines[-1] if lines else fallback


async def run_process(
    args: list[str],
    *,
    capture: bool = True,
    cwd: str | None = None,
    env: dict[str, str] | None = None,
) -> ProcessResult:
    """Run a command; with capture=False its output streams to the terminal."""
    logger.debug("Running: %s", " ".join(args))
    try:
        proc = await asyncio.create_subprocess_exec(
            *args,
            stdout=asyncio.subprocess.PIPE if capture else None,
            stderr=asyncio.subprocess.PIPE if capture else None,
            cwd=cwd,
            env={**os.environ, **env} if env is not None else None,
        )
    except FileNotFoundError:
        return ProcessResult(returncode=127, stderr=f"{args[0]}: command not found")

    stdout, stderr = await proc.communicate()
    return ProcessResult(
        returncode=proc.returncode or 0,
        stdout=stdout.decode() if stdout else "",
        stderr=stderr.decode() if stderr else "",
    )
