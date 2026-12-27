"""Logs command."""

from dataclasses import dataclass
from typing import Annotated, override

import typer

from ..args import BackupEnvironment
from .base import Command


@dataclass(frozen=True)
class LogsArgs:
    """Arguments for `svc logs`."""

    env: BackupEnvironment


class LogsCommand(Command[LogsArgs]):
    """Show the journal of a scheduled backup unit."""

    name = "logs"

    @staticmethod
    @override
    def cli(
        ctx: typer.Context,
        env: Annotated[BackupEnvironment, typer.Argument(case_sensitive=False)],
    ) -> None:
        """Show logs for scheduled backups."""
        LogsCommand.run(ctx, LogsArgs(env=env))

    @override
    async def execute(self, args: LogsArgs) -> int:
        """Page through the unit's journal and return journalctl's exit code."""
        match args.env:
            case BackupEnvironment.local:
                unit = "backup.service"
            case BackupEnvironment.remote:
                unit = "backup-remote.service"
        return await self.ctx.systemctl.logs(unit)
