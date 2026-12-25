{
  whspr = {
    argv = ["/Applications/whspr.app/Contents/MacOS/whspr"],
    schedule = 'Supervised,
    restart = 'Never,
  },
  atuin = {
    argv = ["/opt/homebrew/opt/atuin/bin/atuin", "daemon", "start"],
    schedule = 'Supervised,
    restart = 'Always,
  },
}
