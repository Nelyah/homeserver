# AGENTS.md

Guidance for agents working on the `svc` CLI (Python, Typer). User-facing usage
is in `README.md` and `nix/AGENTS.md`.

## Checks

```bash
nix-shell --run 'ruff check svc tests'
nix-shell --run 'ruff format --check svc tests'
nix-shell --run 'ty check --python "$(command -v python3)"'
nix-shell --run 'python3 -m unittest discover -s tests'
```

- The lefthook pre-commit hook (`lefthook.yml` at the repo root) runs these
  four commands when files in this directory are staged.
  Enable it with `lefthook install`.
- `ty` is strict: `pyproject.toml` turns every rule into an error. Fix the code;
  use `# ty: ignore[rule]` only for deliberate test doubles.
- Do not run `ty` or `ruff` from `uv`/pip here: NixOS cannot execute their
  prebuilt binaries. `shell.nix` provides them.
- Runtime dependencies are listed once, in `python-deps.nix` (used by
  `default.nix` and `shell.nix`); keep `pyproject.toml` in sync.
- Nix flakes only see git-tracked files: `git add` new modules before building.

## Layout

```
svc/
  svc.py            entry point, maps exceptions to exit codes
  config.py         pydantic models of /etc/svc/services.json
  cli/
    parser.py       Typer app, global options, registers COMMANDS
    runtime.py      builds the AppContext, runs a command in asyncio
    context.py      AppContext: config, renderer, lazily built controllers
    args.py         argument types shared by several commands
    command/        one module per CLI command (see below)
  core/             orchestration logic, no CLI or rendering
  controllers/      thin wrappers around external tools (restic, kubectl, helmfile, ...)
tests/              unittest; one file per area
```

Dependencies point downwards: `cli` -> `core` -> `controllers`. `parser.py`
knows no command specifics; a command module must not be imported by `core`.

## Commands

Each command is one module in `svc/cli/command/` holding everything specific
to it:

- an `Args` dataclass (frozen) with the parsed arguments,
- a `Command[Args]` subclass with
  - `name`: the CLI name,
  - `cli`: a `@staticmethod` with the Typer signature; it only builds `Args`
    and calls `<Class>.run(ctx, args)`,
  - `execute(self, args) -> int`: the behaviour, returning the exit code.

Commands never build their own dependencies. The parent class hands them over:

- `Command` (`base.py`) is constructed with the `AppContext`, available as
  `self.ctx` (config, renderer, dry_run, kubernetes, systemctl, ...).
- `DeployCommand` (`deploy_tools.py`) additionally provides `self.tools`
  (docker, helmfile, service inspector) for commands acting on deployed services.

If several commands need the same new dependency, add it to `AppContext` or to
an intermediate parent class like `DeployCommand`, not to each command.

### Adding a command

1. Create `svc/cli/command/<name>.py` with the `Args` dataclass and the
   `Command` subclass. Do not name a module after a builtin (`list.py` broke
   `list[...]` inside the package; hence `list_services.py`).
2. Append the class to `COMMANDS` in `svc/cli/command/__init__.py`; its position
   is the `svc --help` order. Nothing else needs to change.
3. Override `register` only when the command needs special Typer settings
   (see `restic.py`).
4. Shell completion functions live in `completion.py` (backup services) and
   `deploy_tools.py` (deployed services). They run before the root callback, so
   they must read `--config` via `config_path_for_completion` and never raise.

## Conventions

- Classes and dataclasses instead of dictionaries; Enums instead of strings;
  `match` instead of `if`/`elif` chains.
- A dry run (`ctx.dry_run`) must not change anything; controllers log what they
  would run.
- Expected failures raise an `SvcError` subclass (`exceptions.py`) or return a
  non-zero exit code; they are not logged with tracebacks.
- `svc restore` and `svc upgrade` act on the live cluster. Test with unit tests
  and `--dry-run`, not against real services.
