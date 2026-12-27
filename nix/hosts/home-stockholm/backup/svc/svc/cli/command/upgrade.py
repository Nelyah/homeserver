"""Upgrade command: rebuild, import, apply config and restart what is outdated."""

import logging
import os
from dataclasses import dataclass
from logging.handlers import SysLogHandler
from pathlib import Path
from typing import Annotated, override

import typer

from ...core.upgrade import AUDIT_LOGGER, UpgradeOptions, Upgrader
from ...exceptions import EXIT_SERVICE_ACTION_ERROR, EXIT_SUCCESS
from ..renderer import TableColumn, TableRow
from .deploy_tools import DeployCommand, complete_deploy_service

JOURNAL_SOCKET = "/dev/log"
JOURNAL_IDENTIFIER = "svc-upgrade"


def audit_to_journal(*, enabled: bool) -> logging.Logger:
    """
    Send the audit log to journald (`journalctl -t svc-upgrade`), or nowhere.

    The terminal already gets the summary table, so audit records never propagate.
    """
    audit = logging.getLogger(AUDIT_LOGGER)
    audit.propagate = False
    audit.setLevel(logging.INFO)
    for handler in list(audit.handlers):
        audit.removeHandler(handler)
        handler.close()
    if enabled and Path(JOURNAL_SOCKET).exists():
        handler = SysLogHandler(address=JOURNAL_SOCKET)
        handler.ident = f"{JOURNAL_IDENTIFIER}[{os.getpid()}]: "
        audit.addHandler(handler)
    else:
        audit.addHandler(logging.NullHandler())
    return audit


@dataclass(frozen=True)
class UpgradeArgs:
    """Arguments for `svc upgrade`."""

    services: list[str]
    force_build: bool
    sync: bool


class UpgradeCommand(DeployCommand[UpgradeArgs]):
    name = "upgrade"

    @staticmethod
    @override
    def cli(
        ctx: typer.Context,
        services: Annotated[
            list[str],
            typer.Argument(autocompletion=complete_deploy_service, help="Service names, or `all`"),
        ],
        *,
        force_build: Annotated[
            bool,
            typer.Option(
                "--force-build", help="Rebuild local images even if their source is unchanged"
            ),
        ] = False,
        sync: Annotated[
            bool, typer.Option("--sync/--no-sync", help="Apply helmfile config drift")
        ] = True,
    ) -> None:
        """Rebuild, import, apply config and restart whatever `svc status` reports."""
        UpgradeCommand.run(ctx, UpgradeArgs(services=services, force_build=force_build, sync=sync))

    @override
    async def execute(self, args: UpgradeArgs) -> int:
        # A dry run changes nothing, so it leaves no audit trail.
        audit_to_journal(enabled=not self.ctx.dry_run)
        tools = self.tools
        inspector = await tools.inspector()
        names = inspector.catalog.resolve(args.services)
        upgrader = Upgrader(inspector, tools.docker, tools.helmfile, tools.kubernetes)
        report = await upgrader.upgrade(
            names, UpgradeOptions(force_build=args.force_build, sync=args.sync)
        )

        rows = [
            TableRow(cells=[result.service, ", ".join(result.actions)])
            for result in report.results
            if result.actions
        ]
        errors = [
            f"{result.service}: {error}" for result in report.results for error in result.errors
        ]
        if rows:
            title = "Upgrade plan (dry run)" if self.ctx.dry_run else "Upgraded"
            columns = [TableColumn("Service", style="bold"), TableColumn("Actions")]
            self.ctx.renderer.render_table(title, columns, rows, show_lines=False)
        for warning in report.warnings:
            self.ctx.renderer.print_warn(f"still unhealthy: {warning}")
        for error in errors:
            self.ctx.renderer.print_error(error)
        if report.failure is not None:
            self.ctx.renderer.print_error(f"Upgrade stopped: {report.failure}")
            return report.failure.exit_code
        if errors:
            return EXIT_SERVICE_ACTION_ERROR
        if not rows:
            self.ctx.renderer.print_ok("Nothing to upgrade")
        return EXIT_SUCCESS
