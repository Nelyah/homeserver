# These are Vault templates. Only the running agent can populate their destinations.
inputs { site }

{
  "restic-local" = {
    destination = "restic/local.env",
    template =
      m%"
    {{ with secret "homeserver_secrets/data/restic" -}}
    RESTIC_PASSWORD={{ .Data.data.LOCAL_PASSWD }}
    RESTIC_REPOSITORY=%{site.backup}/backups
    {{ end -}}
  "%
      ++ "\n",
  },
  "restic-remote" = {
    destination = "restic/remote.env",
    template =
      m%"
    {{ with secret "homeserver_secrets/data/restic" -}}
    RESTIC_PASSWORD={{ .Data.data.REMOTE_PASSWD }}
    RESTIC_REPOSITORY={{ .Data.data.REMOTE_ADDR }}:/home/chloe/USB/backups
    {{ end -}}
  "%
      ++ "\n",
  },
  pushover = {
    destination = "pushover.env",
    template =
      m%"
    {{ with secret "homeserver_secrets/data/pushover" -}}
    PUSHOVER_TOKEN={{ .Data.data.PUSHOVER_TOKEN }}
    PUSHOVER_USER={{ .Data.data.PUSHOVER_USER }}
    {{ end -}}
  "%
      ++ "\n",
  },
}
