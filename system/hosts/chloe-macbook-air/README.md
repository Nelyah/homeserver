# chloe-macbook-air

On a new Mac, install the Command Line Tools, Homebrew and Jig. Then set the name and apply the
configuration from `system/`:

```sh
sudo scutil --set HostName chloe-macbook-air
sudo scutil --set LocalHostName chloe-macbook-air
jig sync chloe-macbook-air
```

Log out and back in for the preferences to take effect. App sign-ins and macOS permissions stay
manual.
