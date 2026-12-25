{
  enable = true,
  variables = {
    EDITOR = "nvim",
    VISUAL = "nvim",
    HOMEBREW_NO_ANALYTICS = "1",
    GOPATH = "~/.local/share/go",
  },
  path.prepend = ["~/bin", "~/.cargo/bin", "~/.local/share/go/bin", "~/.local/bin"],
}
