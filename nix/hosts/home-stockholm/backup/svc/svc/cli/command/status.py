"""Status command: which services need a rebuild, redeploy or config sync."""

from dataclasses import dataclass
from typing import Annotated, override

import typer

from ...core.deploy import ALL_SERVICES, IssueKind
from ...exceptions import EXIT_SERVICE_ACTION_ERROR, EXIT_SUCCESS
from ..renderer import TableColumn, TableRow
from .deploy_tools import DeployCommand, complete_deploy_service


@dataclass(frozen=True)
class StatusArgs:
    """Arguments for `svc status`."""

    services: list[str]
    show_all: bool
    drift: bool


class StatusCommand(DeployCommand[StatusArgs]):
    name = "status"

    @staticmethod
    @override
    def cli(
        ctx: typer.Context,
        services: Annotated[
            list[str] | None,
            typer.Argument(
                autocompletion=complete_deploy_service,
                show_default=False,
                help="Service names, or `all` (the default)",
            ),
        ] = None,
        *,
        show_all: Annotated[
            bool, typer.Option("--all", "-a", help="Also list services that are up to date")
        ] = False,
        drift: Annotated[
            bool, typer.Option("--drift/--no-drift", help="Check helmfile config drift")
        ] = True,
    ) -> None:
        """Show services that need a rebuild, redeploy or config sync (default: all)."""
        StatusCommand.run(ctx, StatusArgs(services=services or [], show_all=show_all, drift=drift))

    @override
    async def execute(self, args: StatusArgs) -> int:
        inspector = await self.tools.inspector()
        names = inspector.catalog.resolve(args.services or [ALL_SERVICES])
        statuses = await inspector.inspect(names, config=args.drift)

        rows: list[TableRow] = []
        for status in statuses:
            if not status.issues and args.show_all:
                rows.append(TableRow(cells=[status.name, self.ctx.renderer.format_check(True), ""]))
            rows += [
                TableRow(cells=[status.name, issue.kind.value, issue.detail])
                for issue in status.issues
            ]

        outdated = sum(1 for status in statuses if status.issues)
        if rows:
            columns = [
                TableColumn("Service", style="bold"),
                TableColumn("Status"),
                TableColumn("Detail"),
            ]
            self.ctx.renderer.render_table("Services", columns, rows, show_lines=False)
        if outdated == 0:
            self.ctx.renderer.print_ok(f"All {len(statuses)} service(s) are up to date")
        # Outdated is a finding, not a failure; a check that could not run is.
        if any(status.has(IssueKind.UNKNOWN) for status in statuses):
            return EXIT_SERVICE_ACTION_ERROR
        return EXIT_SUCCESS
