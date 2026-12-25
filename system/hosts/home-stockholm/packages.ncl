inputs { pkgs }

let system = with pkgs; [
  beets,
  build-essential,
  cargo,
  davfs2,
  duf,
  e2fsprogs,
  ethtool,
  gdb,
  ghostty-terminfo,
  net-tools,
  python3-pip,
  rustup,
  smartmontools,
  sudo,
  zsh,
]
in
let mail = with pkgs; [
  isync,
  msmtp,
  neomutt,
  notmuch,
]
in
let cluster = with pkgs; [
  k9s,
  vault,
]
in
{ packages = system @ mail @ cluster }
