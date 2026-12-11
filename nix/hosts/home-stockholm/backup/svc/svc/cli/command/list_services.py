"""List services command."""

from dataclasses import dataclass
from typing import Annotated

import typer

from ...config import ServiceConfig
from ...controllers import unit_last_success
from ...exceptions import EXIT_SUCCESS
from ..args import BackupEnvironment
from ..renderer import TableColumn, TableRow
from .base import Command


@dataclass(frozen=True)
class ListArgs:
    """Arguments for `svc list`."""

    backup_env: str


def _last_backup_ok(*, backup_enabled: bool, global_last_ok: bool | None) -> bool:
    """Return the last backup result for this service based on global unit state."""
    if not backup_enabled:
        return False
    return bool(global_last_ok is True)


def _target_summary(svc: ServiceConfig) -> str:
    """Summarize configured backup targets."""
    parts: list[str] = []
    if svc.backup.paths:
        parts.append(f"{len(svc.backup.paths)} path(s)")
    if svc.backup.kubernetes is not None and svc.backup.kubernetes.pvcs:
        parts.append(f"{len(svc.backup.kubernetes.pvcs)} pvc(s)")
    return ", ".join(parts) if parts else "-"


def _tag_summary(svc: ServiceConfig) -> str:
    """Summarize restic tags."""
    return ", ".join(svc.backup.tags) if svc.backup.tags else "-"


class ListCommand(Command[ListArgs]):
    """List all services and their status."""

    name = "list"

    @staticmethod
    def cli(
        ctx: typer.Context,
        backup_env: Annotated[
            BackupEnvironment,
            typer.Option(
                "--backup-env",
                case_sensitive=False,
                help="Which systemd backup unit to check for last result",
                show_default=True,
            ),
        ] = BackupEnvironment.local,
    ) -> None:
        """List services and their backup status."""
        ListCommand.run(ctx, ListArgs(backup_env=backup_env.value))

    async def execute(self, args: ListArgs) -> int:
        """Render a table of configured backup services."""
        services = sorted(self.ctx.config.services.keys())
        if not services:
            self.ctx.renderer.print_warn("No services found in config")
            return EXIT_SUCCESS

        backup_env = args.backup_env
        global_backup_unit = "backup.service" if backup_env == "local" else "backup-remote.service"

        global_last_ok = await unit_last_success(self.ctx.systemctl, global_backup_unit)

        columns = [
            TableColumn("Service", style="bold"),
            TableColumn("Backup", justify="center"),
            TableColumn("Targets"),
            TableColumn("Tags"),
            TableColumn(f"Last ({backup_env})", justify="center"),
        ]

        rows: list[TableRow] = []
        for name in services:
            svc = self.ctx.config.services[name]
            backup_ok = bool(svc.backup.enable)
            last_ok = _last_backup_ok(backup_enabled=backup_ok, global_last_ok=global_last_ok)

            rows.append(
                TableRow(
                    cells=[
                        name,
                        self.ctx.renderer.format_check(backup_ok),
                        _target_summary(svc),
                        _tag_summary(svc),
                        self.ctx.renderer.format_check(last_ok),
                    ]
                )
            )

        self.ctx.renderer.render_table("Services", columns, rows)

        if global_last_ok is None:
            self.ctx.renderer.print_warn(
                f"Could not determine last result for {global_backup_unit}"
            )

        return EXIT_SUCCESS
