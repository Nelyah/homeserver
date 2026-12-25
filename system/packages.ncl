inputs { pkgs }

let utilities = with pkgs; [
  bash,
  ca-certificates,
  coreutils,
]
in
let shell = with pkgs; [
  zsh,
  atuin,
  bat,
  btop,
  delta,
  dig,
  eza,
  fd,
  fzf,
  gh,
  gnupg,
  htop,
  jq,
  lf,
  lnav,
  ncdu,
  nmap,
  ripgrep,
  tig,
  tmux,
  tree,
  yadm,
  yq,
]
in
let applications = with pkgs; [
  ansible,
  curl,
  exiftool,
  ffmpeg,
  flac,
  graphviz,
  hugo,
  imagemagick,
  rclone,
  rsync,
  unzip,
  wget,
  yt-dlp,
]
in
let editors = with pkgs; [
  emacs,
  neovim,
  tree-sitter,
  universal-ctags,
]
in
let development = with pkgs; [
  ccache,
  clang,
  cmake,
  gcc,
  gettext,
  go,
  lua & { version = "5.2" },
  make,
  ninja,
  nodejs,
  pkg-config,
  python,
  yarn,
]
in
{ packages = utilities @ shell @ applications @ editors @ development }
