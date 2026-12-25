{
  home.".local/libexec/cargo-clean" = file "cargo-clean",

  jobs.cargo-clean = {
    argv = ["/Users/chloe/.local/libexec/cargo-clean", "/Users/chloe/builds", "14"],
    schedule = { hour = 12, missed = 'Skip },
  },
}
