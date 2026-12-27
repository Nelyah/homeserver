"""Direct Restic command passthrough."""

from __future__ import annotations

from dataclasses import dataclass
from typing import Annotated, override

import typer

from ...config import load_restic_env
from ..args import BackupEnvironment  # noqa: TC001 - Typer resolves annotations at runtime
from .base import Command


@dataclass(frozen=True)
class ResticArgs:
    """Arguments for `svc restic`."""

    env: str
    command: tuple[str, ...]


class ResticCommand(Command[ResticArgs]):
    """Run an arbitrary Restic command against a configured repository."""

    name = "restic"

    @classmethod
    @override
    def register(cls, app: typer.Typer) -> None:
        """Register the passthrough while keeping its parsing policy local."""
        app.command(
            cls.name,
            context_settings={
                "allow_extra_args": True,
                "allow_interspersed_args": False,
                "ignore_unknown_options": True,
            },
        )(cls.cli)

    @staticmethod
    @override
    def cli(
        ctx: typer.Context,
        env: Annotated[
            BackupEnvironment,
            typer.Argument(case_sensitive=False),
        ],
    ) -> None:
        """Run Restic directly against a configured repository."""
        if not ctx.args:
            typer.echo("Error: Missing Restic command.", err=True)
            raise typer.Exit(code=2)
        ResticCommand.run(ctx, ResticArgs(env=env.value, command=tuple(ctx.args)))

    @override
    async def execute(self, args: ResticArgs) -> int:
        """Load the selected repository environment and invoke Restic."""
        env_vars = load_restic_env(self.ctx.config.paths.secrets_root, args.env)
        restic = self.ctx.create_restic_runner(env_vars)
        return await restic.run(list(args.command))
