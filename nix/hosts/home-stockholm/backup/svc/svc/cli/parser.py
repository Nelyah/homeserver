"""Typer application for the svc CLI."""

from typing import Annotated

import typer

from .command import COMMANDS
from .runtime import GlobalOptions, setup_logging

app = typer.Typer(context_settings={"help_option_names": ["-h", "--help"]})


@app.callback()
def cli(
    ctx: typer.Context,
    config: Annotated[
        str,
        typer.Option("--config", "-c", help="Path to services JSON config", show_default=True),
    ] = "/etc/svc/services.json",
    verbose: Annotated[
        bool,
        typer.Option("--verbose", "-v", help="Enable verbose output"),
    ] = False,
    dry_run: Annotated[
        bool,
        typer.Option("--dry-run", "-n", help="Show actions without executing"),
    ] = False,
) -> None:
    """Manage homeserver services: backups, restores, status and upgrades."""
    setup_logging(verbose=verbose)
    ctx.obj = GlobalOptions(config=config, verbose=verbose, dry_run=dry_run)


for command in COMMANDS:
    command.register(app)
