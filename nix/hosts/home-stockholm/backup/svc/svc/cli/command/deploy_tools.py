"""Parent class, controllers and completion shared by `svc status` and `svc upgrade`."""

import asyncio
from pathlib import Path
from typing import TypeVar

import typer

from ...config import load_config
from ...controllers.docker import DockerController
from ...controllers.git import GitController
from ...controllers.helmfile import HelmfileController
from ...controllers.registry import RegistryController
from ...core.deploy import ALL_SERVICES, ServiceInspector, load_catalog
from ..context import AppContext
from ..renderer import create_renderer
from .base import Command
from .completion import config_path_for_completion

TArgs = TypeVar("TArgs")
_COMPLETION_TIMEOUT_SECONDS = 10


class DeployTools:
    def __init__(self, ctx: AppContext):
        self.repo_root = ctx.config.paths.repo_root
        self.kubernetes = ctx.kubernetes
        self.docker = DockerController(dry_run=ctx.dry_run)
        self.helmfile = HelmfileController(
            str(Path(self.repo_root) / "k8s" / "helmfile.yaml"),
            kubeconfig=ctx.kubernetes.kubeconfig,
            dry_run=ctx.dry_run,
        )

    async def inspector(self) -> ServiceInspector:
        catalog = await load_catalog(self.repo_root, self.helmfile)
        return ServiceInspector(
            catalog,
            kubernetes=self.kubernetes,
            docker=self.docker,
            registry=RegistryController(),
            git=GitController(),
            helmfile=self.helmfile,
        )


class DeployCommand(Command[TArgs]):
    """A command that inspects or changes deployed services; receives DeployTools."""

    def __init__(self, ctx: AppContext) -> None:
        super().__init__(ctx)
        self.tools = DeployTools(ctx)


def complete_deploy_service(ctx: typer.Context, incomplete: str) -> list[str]:
    """Complete a helmfile release or local image name, or `all`."""
    try:
        app_ctx = AppContext(
            config=load_config(config_path_for_completion(ctx)),
            renderer=create_renderer(force_plain=True),
            dry_run=False,
            verbose=False,
        )
        tools = DeployTools(app_ctx)
        catalog = asyncio.run(
            asyncio.wait_for(
                load_catalog(tools.repo_root, tools.helmfile), _COMPLETION_TIMEOUT_SECONDS
            )
        )
    except Exception:  # noqa: BLE001 - completion must never fail
        return []
    return sorted(name for name in [*catalog.names, ALL_SERVICES] if name.startswith(incomplete))
