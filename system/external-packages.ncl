inputs { pkgs }

let tools = with pkgs; [
  alejandra,
  devcontainer,
  lefthook,
  nixd,
  nixfmt,
  ollama,
  pyright,
  ruff,
  taplo,
  uv,
  zig,
]
in
let agents = with pkgs; [
  claude-agent-acp,
  claude-code,
  codex,
  codex-acp,
  cursor-cli,
]
in
{ packages = tools @ agents }
