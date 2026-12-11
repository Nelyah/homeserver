"""Argument types shared by several commands."""

from __future__ import annotations

from enum import StrEnum


class BackupEnvironment(StrEnum):
    """Configured backup repository environments."""

    local = "local"
    remote = "remote"
