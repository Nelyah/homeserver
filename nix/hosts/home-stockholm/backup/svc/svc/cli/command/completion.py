"""Shell completion of backup-enabled service names."""

import json
from pathlib import Path
from typing import Any, cast

import typer

DEFAULT_CONFIG_PATH = "/etc/svc/services.json"


def config_path_for_completion(ctx: typer.Context) -> str:
    """The --config value typed so far; the root callback has not run yet."""
    config_param = (ctx.find_root().params or {}).get("config")
    return config_param if isinstance(config_param, str) else DEFAULT_CONFIG_PATH


def _load_services_for_completion(config_path: str, *, backup_only: bool) -> list[str]:
    """Load service names from the JSON config for shell completion."""
    try:
        with Path(config_path).open() as f:
            raw: Any = json.load(f)
    except (OSError, json.JSONDecodeError):
        return []

    if not isinstance(raw, dict):
        return []

    data = cast("dict[str, Any]", raw)
    raw_services: Any = data.get("services") or {}
    if not isinstance(raw_services, dict):
        return []

    services_obj = cast("dict[str, Any]", raw_services)

    if not backup_only:
        return list(services_obj.keys())

    services: list[str] = []
    for name, spec in services_obj.items():
        if not isinstance(spec, dict):
            continue
        spec_dict = cast("dict[str, Any]", spec)
        backup_obj = spec_dict.get("backup")
        if not isinstance(backup_obj, dict):
            continue
        backup = cast("dict[str, Any]", backup_obj)
        if bool(backup.get("enable", False)):
            services.append(name)
    return services


def _complete_services(
    ctx: typer.Context,
    incomplete: str,
    *,
    allow_all: bool,
) -> list[str]:
    """Return configured backup service names matching the partial value."""
    services = _load_services_for_completion(config_path_for_completion(ctx), backup_only=True)
    if allow_all:
        services.append("all")
    return sorted({service for service in services if service.startswith(incomplete)})


def complete_backup_service(ctx: typer.Context, incomplete: str) -> list[str]:
    """Complete the name of a backup-enabled service."""
    return _complete_services(ctx, incomplete, allow_all=False)


def complete_backup_service_or_all(ctx: typer.Context, incomplete: str) -> list[str]:
    """Complete a backup-enabled service name or the `all` selector."""
    return _complete_services(ctx, incomplete, allow_all=True)
