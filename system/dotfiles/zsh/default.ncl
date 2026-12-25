(import "../shell")
& {
  programs.zsh = import "settings.ncl",
  home = {
    ".zshenv" = file ".zshenv",
    ".zshrc" = file ".zshrc",
    ".config/zsh/plugins/oh-my-zsh" = file "oh-my-zsh",
    ".config/zsh/plugins/zsh-async" = file "zsh-async",
  },
}
