"""Shared Typer command execution helpers."""

from __future__ import annotations

import asyncio
import logging
import signal
import sys
from dataclasses import dataclass
from typing import TYPE_CHECKING, TypeVar

import typer
from rich.logging import RichHandler

from ..config import load_config
from .context import AppContext
from .renderer import create_renderer

if TYPE_CHECKING:
    from .command.base import Command

TArgs = TypeVar("TArgs")


@dataclass(frozen=True)
class GlobalOptions:
    """Global options parsed by Typer."""

    config: str
    verbose: bool
    dry_run: bool


def setup_logging(*, verbose: bool) -> None:
    """Configure logging based on verbosity."""
    level = logging.DEBUG if verbose else logging.INFO

    if sys.stderr.isatty():
        logging.basicConfig(
            level=level,
            format="%(message)s",
            datefmt="%Y-%m-%d %H:%M:%S",
            handlers=[
                RichHandler(
                    rich_tracebacks=verbose,
                    show_time=verbose,
                    show_level=True,
                    show_path=False,
                )
            ],
        )
        return

    fmt = (
        "%(asctime)s [%(levelname)s] %(name)s: %(message)s"
        if verbose
        else "%(levelname)s: %(message)s"
    )
    logging.basicConfig(level=level, format=fmt, datefmt="%Y-%m-%d %H:%M:%S")


def _get_app_ctx(ctx: typer.Context) -> AppContext:
    """Create the application context from global Typer options."""
    options = ctx.ensure_object(GlobalOptions)
    config = load_config(options.config)
    renderer = create_renderer()
    return AppContext(
        config=config,
        renderer=renderer,
        dry_run=options.dry_run,
        verbose=options.verbose,
    )


async def _execute_command(command: Command[TArgs], args: TArgs) -> int:
    """Execute a command while translating SIGTERM into graceful cancellation."""
    loop = asyncio.get_running_loop()
    task = asyncio.current_task()
    signal_handler_installed = False

    if task is not None:

        def cancel_command() -> None:
            if task.cancelling() == 0:
                task.cancel()

        try:
            loop.add_signal_handler(signal.SIGTERM, cancel_command)
            signal_handler_installed = True
        except NotImplementedError:  # pragma: no cover - Unix-only production path
            pass

    try:
        return await command.execute(args)
    finally:
        if signal_handler_installed:
            loop.remove_signal_handler(signal.SIGTERM)


def run_command(ctx: typer.Context, command_type: type[Command[TArgs]], args: TArgs) -> None:
    """Construct a command with its AppContext and run it in an isolated event loop."""
    command = command_type(_get_app_ctx(ctx))
    try:
        exit_code = asyncio.run(_execute_command(command, args))
        raise typer.Exit(code=exit_code)
    except (KeyboardInterrupt, asyncio.CancelledError):
        raise typer.Exit(code=130) from None
