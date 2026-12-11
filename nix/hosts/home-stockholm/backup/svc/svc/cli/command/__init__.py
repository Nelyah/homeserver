"""CLI commands: one module per command."""

from typing import Any

from .backup import BackupCommand
from .base import Command
from .list_backups import ListBackupsCommand
from .list_services import ListCommand
from .logs import LogsCommand
from .restic import ResticCommand
from .restore import RestoreCommand
from .status import StatusCommand
from .upgrade import UpgradeCommand

# Every command of the CLI, in `svc --help` order. Add new commands here.
COMMANDS: list[type[Command[Any]]] = [
    ResticCommand,
    ListCommand,
    ListBackupsCommand,
    LogsCommand,
    BackupCommand,
    RestoreCommand,
    StatusCommand,
    UpgradeCommand,
]

__all__ = ["COMMANDS", "Command"]
