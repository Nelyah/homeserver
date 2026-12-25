inputs { pkgs }

let development = with pkgs; [
  clang & { version = "21" },
  docker,
  forgejo-cli,
  gcc & { version = "15" },
  git,
  # gitui,
  go & { version = "1.26" },
  libiconv,
  nodejs & { version = "24" },
  python & { version = "3.13" },
  texinfo,
  tree-sitter-cli,
  zig & { version = "0.16" },
]
in
let applications = with pkgs; [
  anki,
  calibre,
  db-browser-for-sqlite,
  discord,
  easy-move-resize,
  firefox,
  font-hack-nerd-font,
  # ghostty,
  iterm2,
  karabiner-elements,
  obsidian,
  qbittorrent,
  raycast,
  rectangle-pro,
  # signal,
  spotify,
  tailscale,
  telegram,
  ticktick,
  tor-browser,
  whisky,
  xld,
]
in
{ packages = development @ applications }
