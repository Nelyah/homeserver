export inputs { pkgs, dotfiles }

{
  import "packages.ncl";

  users.chloe.dotfiles = with dotfiles; [
    git,
    zsh,
    tmux,
    ghostty,
    alacritty,
    alot,
    astroid,
    atuin,
    bash,
    beets,
    bin,
    claude,
    cmus,
    flake8,
    gitui,
    herdr,
    i3,
    ipython,
    karabiner,
    khal,
    khard,
    kitty,
    lf,
    mutt,
    nvim,
    pi,
    ranger,
    rofi,
    screen,
    task,
    tig,
    ulauncher,
    vdirsyncer,
    xorg,
  ],

  users.chloe =
    (import "cargo-clean")
    & {
      directories = ["Pictures/screenshots"],
      jobs = import "jobs.ncl",
      programs.rust = { enable = true, toolchain = "stable" },
      security.sudo.touchId = true,
      keyboard.remap.CapsLock = 'Control,
      macos = import "preferences.ncl",
    },
}
