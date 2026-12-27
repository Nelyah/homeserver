"""Restore command."""

import logging
from dataclasses import dataclass
from typing import Annotated, override

import typer

from ...config import load_restic_env
from ...core import K3sRestoreOrchestrator, RestoreOrchestrator, require_root, validate_service
from ..args import BackupEnvironment
from .base import Command
from .completion import complete_backup_service

logger = logging.getLogger("svc.cli.restore")


@dataclass(frozen=True)
class RestoreArgs:
    """Arguments for `svc restore`."""

    env: str
    service: str
    snapshot: str
    verify_includes: bool


class RestoreCommand(Command[RestoreArgs]):
    """Restore a service from backup."""

    name = "restore"

    @staticmethod
    @override
    def cli(
        ctx: typer.Context,
        env: Annotated[BackupEnvironment, typer.Argument(case_sensitive=False)],
        service: Annotated[str, typer.Argument(autocompletion=complete_backup_service)],
        snapshot: Annotated[str, typer.Argument()] = "latest",
        *,
        verify_includes: Annotated[
            bool,
            typer.Option(
                "--verify-includes",
                help="Check snapshot contains each configured path/PVC before restoring",
            ),
        ] = False,
    ) -> None:
        """Restore a service from a snapshot (default: `latest`)."""
        RestoreCommand.run(
            ctx,
            RestoreArgs(
                env=env.value,
                service=service,
                snapshot=snapshot,
                verify_includes=verify_includes,
            ),
        )

    @override
    async def execute(self, args: RestoreArgs) -> int:
        """Restore a service snapshot and render results."""
        env = args.env
        service_name = args.service
        snapshot_spec = args.snapshot
        verify_includes = args.verify_includes

        require_root(f"restore {service_name}")

        svc = validate_service(self.ctx.config, service_name)

        # Load restic environment
        env_vars = load_restic_env(self.ctx.config.paths.secrets_root, env)
        restic = self.ctx.create_restic_runner(env_vars)

        self.ctx.renderer.print_heading(f"Restore: {service_name} ({env})")

        if self.ctx.dry_run:
            self.ctx.renderer.print_warn("Dry run enabled: no changes will be made")

        if svc.name == "k3s":
            result = await K3sRestoreOrchestrator(
                restic,
                dry_run=self.ctx.dry_run,
            ).restore_service(
                svc=svc,
                snapshot_spec=snapshot_spec,
                verify_inputs=verify_includes,
            )

            if result.success:
                self.ctx.renderer.print_ok(result.message)
            else:
                self.ctx.renderer.print_error(result.message)
            return result.exit_code

        # Create orchestrator
        orchestrator = RestoreOrchestrator(
            config=self.ctx.config,
            restic=restic,
            kubernetes=self.ctx.kubernetes,
            path_resolver=self.ctx.path_resolver,
        )

        # Execute restore
        result = await orchestrator.restore_service(
            svc=svc,
            snapshot_spec=snapshot_spec,
            verify_includes=verify_includes,
        )

        if result.missing_in_snapshot:
            self.ctx.renderer.print_warn(
                "Snapshot is missing some expected paths "
                "(likely volumes added after snapshot): " + ", ".join(result.missing_in_snapshot)
            )

        if result.success:
            self.ctx.renderer.print_ok(result.message)
        else:
            self.ctx.renderer.print_error(result.message)

        return result.exit_code
