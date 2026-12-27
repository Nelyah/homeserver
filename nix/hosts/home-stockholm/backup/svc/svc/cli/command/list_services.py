"""List services: where they are reachable, who can reach them, whether they are backed up."""

from dataclasses import dataclass
from typing import Annotated, override

import typer

from ...config import ServiceConfig
from ...controllers import unit_last_success
from ...core.exposure import Access, ServiceSites, group_sites, load_sites
from ...exceptions import EXIT_SUCCESS
from ..args import BackupEnvironment
from ..renderer import TableColumn, TableRow
from .deploy_tools import DeployCommand

_PUBLIC = (Access.PUBLIC, Access.PUBLIC_PARTLY_GATED)
_COLUMNS = [
    TableColumn("Service", style="bold"),
    TableColumn("URL"),
    TableColumn("Geo"),
    TableColumn("Backup", justify="center"),
]


@dataclass(frozen=True)
class ListArgs:
    """Arguments for `svc list`."""

    backup_env: BackupEnvironment
    public_only: bool


@dataclass(frozen=True)
class Entry:
    """One row: a service reached through one site (or through none)."""

    service: str
    url: str
    geo: str
    access: Access
    backed_up: bool


def _section_title(access: Access) -> str:
    match access:
        case Access.PUBLIC:
            return "Public: internet, app login only"
        case Access.PUBLIC_PARTLY_GATED:
            return "Public, some paths behind SSO or tailnet"
        case Access.SSO:
            return "SSO: internet behind Pocket ID"
        case Access.TAILNET:
            return "Tailnet only: LAN and Tailscale"
        case Access.INTERNAL:
            return "Internal: no Caddy route"


def _namespace_backups(services: dict[str, ServiceConfig], namespace: str) -> list[str]:
    """Backup entries covering a Kubernetes namespace."""
    return sorted(
        name
        for name, svc in services.items()
        if svc.backup.enable
        and svc.backup.kubernetes is not None
        and svc.backup.kubernetes.namespace == namespace
    )


def _host_backups(services: dict[str, ServiceConfig]) -> list[str]:
    """Backup entries that only cover host paths, not a Kubernetes namespace."""
    return sorted(
        name
        for name, svc in services.items()
        if svc.backup.enable and svc.backup.kubernetes is None
    )


def _entries(service: ServiceSites, *, backed_up: bool) -> list[Entry]:
    if not service.sites:
        return [Entry(service.name, "-", "-", Access.INTERNAL, backed_up)]
    return [
        Entry(service.name, ", ".join(site.addresses), site.geo, site.access, backed_up)
        for site in service.sites
    ]


class ListCommand(DeployCommand[ListArgs]):
    """List services, their URLs, exposure and backup."""

    name = "list"

    @staticmethod
    @override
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
        *,
        public_only: Annotated[
            bool,
            typer.Option("--public", "-p", help="Only services reachable without SSO"),
        ] = False,
    ) -> None:
        """List services by exposure (public, SSO, tailnet, internal) with URLs and backups."""
        ListCommand.run(ctx, ListArgs(backup_env=backup_env, public_only=public_only))

    @override
    async def execute(self, args: ListArgs) -> int:
        """Render one table per access level, most exposed first."""
        renderer = self.ctx.renderer
        config_services = self.ctx.config.services
        entries = [
            entry
            for service in group_sites(
                await self.tools.helmfile.releases(), load_sites(self.tools.repo_root)
            )
            for entry in _entries(
                service, backed_up=bool(_namespace_backups(config_services, service.namespace))
            )
        ]
        entries.sort(key=lambda entry: (entry.service, entry.url))

        sections = _PUBLIC if args.public_only else tuple(Access)
        for access in sections:
            rows = [
                TableRow(
                    cells=[
                        entry.service,
                        entry.url,
                        entry.geo,
                        renderer.format_check(entry.backed_up),
                    ]
                )
                for entry in entries
                if entry.access is access
            ]
            if rows:
                renderer.render_table(_section_title(access), _COLUMNS, rows, show_lines=False)

        renderer.print_info("LAN and Tailscale clients skip SSO and geo blocks.")
        host_backups = _host_backups(config_services)
        if host_backups:
            renderer.print_info(f"Host path backups: {', '.join(host_backups)}")

        unit = (
            "backup.service"
            if args.backup_env is BackupEnvironment.local
            else "backup-remote.service"
        )
        match await unit_last_success(self.ctx.systemctl, unit):
            case True:
                renderer.print_ok(f"Last {args.backup_env.value} backup succeeded ({unit})")
            case False:
                renderer.print_error(f"Last {args.backup_env.value} backup failed ({unit})")
            case None:
                renderer.print_warn(f"Could not determine last result for {unit}")

        return EXIT_SUCCESS
