"""Backup command."""

from dataclasses import dataclass
from typing import Annotated, override

import typer

from ...config import ServiceConfig, load_restic_env
from ...core import BackupOrchestrator, BackupResult, require_root
from ...exceptions import EXIT_SUCCESS
from ..args import BackupEnvironment
from ..renderer import TableColumn, TableRow
from .base import Command
from .completion import complete_backup_service_or_all


@dataclass(frozen=True)
class BackupArgs:
    """Arguments for `svc backup`."""

    env: str
    service: str


class BackupCommand(Command[BackupArgs]):
    """Run backup for one or all services."""

    name = "backup"

    @staticmethod
    @override
    def cli(
        ctx: typer.Context,
        env: Annotated[BackupEnvironment, typer.Argument(case_sensitive=False)],
        service: Annotated[str, typer.Argument(autocompletion=complete_backup_service_or_all)],
    ) -> None:
        """Run backups"""
        BackupCommand.run(ctx, BackupArgs(env=env.value, service=service))

    @override
    async def execute(self, args: BackupArgs) -> int:
        """Execute backups and render a plan + summary."""
        env = args.env
        orchestrator = self._orchestrator(env)
        services: list[ServiceConfig] = orchestrator.get_backup_services(args.service)
        if not services:
            self.ctx.renderer.print_warn("No services with backup enabled")
            return EXIT_SUCCESS

        self._require_root_if_needed(services)

        self._render_plan(orchestrator, env, services)
        results, overall_status = await self._run_backups(orchestrator, env, services)
        self._render_results(results)
        return overall_status

    def _orchestrator(self, env: str) -> BackupOrchestrator:
        """Create a BackupOrchestrator for the selected restic env."""
        env_vars = load_restic_env(self.ctx.config.paths.secrets_root, env)
        restic = self.ctx.create_restic_runner(env_vars)
        return BackupOrchestrator(
            config=self.ctx.config,
            restic=restic,
            kubernetes=self.ctx.kubernetes,
            path_resolver=self.ctx.path_resolver,
        )

    def _require_root_if_needed(self, services: list[ServiceConfig]) -> None:
        """Require root if backup needs host or Kubernetes state access."""
        for svc in services:
            if svc.backup.kubernetes is not None or svc.backup.pre_backup_commands:
                require_root(f"backup {svc.name}")

    def _render_plan(
        self,
        orchestrator: BackupOrchestrator,
        env: str,
        services: list[ServiceConfig],
    ) -> None:
        """Render the backup plan table."""
        columns = [
            TableColumn("Service", style="bold"),
            TableColumn("Scale down", justify="center"),
            TableColumn("Paths", justify="right"),
            TableColumn("PVCs", justify="right"),
            TableColumn("Tags"),
        ]

        rows: list[TableRow] = []
        for svc in services:
            plan = orchestrator.create_backup_plan(svc)
            scale_display = "yes" if plan.scales_down else "no"
            rows.append(
                TableRow(
                    cells=[
                        plan.service_name,
                        scale_display,
                        str(plan.paths_count),
                        str(plan.pvcs_count),
                        ", ".join(plan.tags),
                    ]
                )
            )

        self.ctx.renderer.render_table(f"Backup plan ({env})", columns, rows)

    async def _run_backups(
        self,
        orchestrator: BackupOrchestrator,
        env: str,
        services: list[ServiceConfig],
    ) -> tuple[list[tuple[str, int]], int]:
        """Run backups for each service and return (results, overall_status)."""
        results: list[tuple[str, int]] = []
        overall_status = EXIT_SUCCESS

        for svc in services:
            self.ctx.renderer.print_heading(f"Backup: {svc.name} ({env})")
            if self.ctx.dry_run:
                self.ctx.renderer.print_warn("Dry run enabled: no changes will be made")

            result = await orchestrator.backup_service(svc)
            if result.exit_code != EXIT_SUCCESS:
                overall_status = result.exit_code
            self._render_backup_result(svc.name, result)
            results.append((svc.name, result.exit_code))

        return results, overall_status

    def _render_backup_result(self, name: str, result: BackupResult) -> None:
        """Render per-service backup result messages."""
        if result.success:
            self.ctx.renderer.print_ok(result.message)
        else:
            self.ctx.renderer.print_error(result.message)
            if result.missing_paths:
                missing = ", ".join(result.missing_paths)
                self.ctx.renderer.print_error(f"Missing paths: {missing}")

        if result.forget_status is not None and result.forget_status != 0:
            self.ctx.renderer.print_warn(
                f"Forget failed for {name} (exit code {result.forget_status})"
            )

    def _render_results(self, results: list[tuple[str, int]]) -> None:
        """Render the final backup summary table."""
        columns = [
            TableColumn("Service", style="bold"),
            TableColumn("Result"),
        ]
        rows = [
            TableRow(
                cells=[
                    name,
                    "OK" if code == EXIT_SUCCESS else f"FAIL ({code})",
                ]
            )
            for name, code in results
        ]
        self.ctx.renderer.render_table("Backup results", columns, rows)
