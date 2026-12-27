"""List snapshots command."""

from dataclasses import dataclass
from typing import TYPE_CHECKING, Annotated, override

import typer

from ...config import load_restic_env
from ...core import require_root, validate_service
from ...exceptions import EXIT_SUCCESS
from ..args import BackupEnvironment
from ..renderer import TableColumn, TableRow
from .base import Command
from .completion import complete_backup_service

if TYPE_CHECKING:
    from ...controllers.restic import ResticSnapshot


@dataclass(frozen=True)
class ListBackupsArgs:
    """Arguments for `svc list-backups`."""

    env: str
    service: str


class ListBackupsCommand(Command[ListBackupsArgs]):
    """List snapshots for a service."""

    name = "list-backups"

    @staticmethod
    @override
    def cli(
        ctx: typer.Context,
        env: Annotated[BackupEnvironment, typer.Argument(case_sensitive=False)],
        service: Annotated[str, typer.Argument(autocompletion=complete_backup_service)],
    ) -> None:
        """List restic snapshots for a service."""
        ListBackupsCommand.run(ctx, ListBackupsArgs(env=env.value, service=service))

    @override
    async def execute(self, args: ListBackupsArgs) -> int:
        """List snapshots for a service and show configured backup targets."""
        env = args.env
        service_name = args.service

        svc = validate_service(self.ctx.config, service_name)
        if svc.backup.kubernetes is not None:
            require_root(f"list backups for {service_name}")
        path_resolver = self.ctx.path_resolver

        resolved, missing = await path_resolver.resolve_all(svc.backup.paths, svc.backup.kubernetes)

        # Show backup contents table
        columns = [
            TableColumn("Type", style="bold"),
            TableColumn("Name/path"),
            TableColumn("Filesystem path"),
            TableColumn("Exists", justify="center"),
        ]

        rows: list[TableRow] = []
        rows = [
            TableRow(
                cells=[
                    rp.source_type,
                    rp.source_name,
                    rp.filesystem_path,
                    self.ctx.renderer.format_check(rp.exists),
                ]
            )
            for rp in resolved
        ]

        if not resolved:
            rows.append(TableRow(cells=["—", "—", "—", "—"]))

        self.ctx.renderer.render_table(f"Backup contents: {service_name}", columns, rows)

        if missing:
            self.ctx.renderer.print_warn(
                "Some configured backup targets do not exist: " + ", ".join(missing)
            )

        # Load restic env and list snapshots
        env_vars = load_restic_env(self.ctx.config.paths.secrets_root, env)
        restic = self.ctx.create_restic_runner(env_vars)

        tag = svc.restore.tag
        snapshots: list[ResticSnapshot] = await restic.snapshots([tag])

        if not snapshots:
            self.ctx.renderer.print_info(
                f"No snapshots found for {service_name} (tag: {tag}) in {env}"
            )
            return EXIT_SUCCESS

        # Show snapshots table
        snap_columns = [
            TableColumn("ID", style="bold"),
            TableColumn("Time"),
            TableColumn("Hostname"),
        ]

        snap_rows: list[TableRow] = []
        for snap in snapshots:
            snap_id = (snap.get("id") or "")[:8]
            time = (snap.get("time") or "")[:19]
            hostname = snap.get("hostname") or ""
            snap_rows.append(TableRow(cells=[snap_id, time, hostname]))

        self.ctx.renderer.render_table(
            f"Snapshots for {service_name} ({env})", snap_columns, snap_rows
        )

        return EXIT_SUCCESS
