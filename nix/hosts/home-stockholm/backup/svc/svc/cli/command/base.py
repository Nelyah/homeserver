"""Base class every CLI command derives from."""

from abc import ABC, abstractmethod
from collections.abc import Callable
from typing import ClassVar, Generic, TypeVar

import typer

from ..context import AppContext
from ..runtime import run_command

TArgs = TypeVar("TArgs")


class Command(ABC, Generic[TArgs]):
    """
    A CLI command.

    A subclass declares its `name`, its Typer signature (`cli`) and its
    behaviour (`execute`). It is constructed with the AppContext, so it never
    builds its own dependencies.
    """

    name: ClassVar[str]
    # Typer entry point: parses the command line into TArgs and calls `cls.run`.
    cli: ClassVar[Callable[..., None]]

    def __init__(self, ctx: AppContext) -> None:
        self.ctx = ctx

    @classmethod
    def register(cls, app: typer.Typer) -> None:
        """Add this command to the Typer app."""
        app.command(cls.name)(cls.cli)

    @classmethod
    def run(cls, typer_ctx: typer.Context, args: TArgs) -> None:
        """Build the AppContext from the global options and execute the command."""
        run_command(typer_ctx, cls, args)

    @abstractmethod
    async def execute(self, args: TArgs) -> int:
        """Execute the command and return its exit code."""
        ...
