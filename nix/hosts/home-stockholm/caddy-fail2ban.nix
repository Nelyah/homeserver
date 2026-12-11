# fail2ban jails fed by Caddy's access log.
#
# Caddy runs with hostNetwork and sees real client IPs, so banning remote_ip in
# the host firewall drops traffic before TLS. Caddy writes a copy of its JSON
# access log to /var/log/caddy (see the `access_log` snippet in
# k8s/caddy/config/Caddyfile); pod log paths change on every restart, which
# fail2ban can't follow.
#
# Manual ban:  sudo fail2ban-client set caddy-scanner banip 1.2.3.4
# Unban:       sudo fail2ban-client set caddy-scanner unbanip 1.2.3.4
# List:        sudo fail2ban-client status caddy-scanner
{pkgs, ...}: let
  logpath = "/var/log/caddy/access.log";

  # Caddy JSON: {"level":..,"ts":1794173827.79,..,"request":{"remote_ip":"1.2.3.4",..,"uri":"/x",..},..,"status":404,..}
  requestPrefix = ''^\{.*"request":\{"remote_ip":"<ADDR>",'';
  datepattern = ''"ts":{EPOCH}'';

  jail = settings:
    {
      backend = "auto"; # module default is systemd; this reads a file
      inherit logpath;
      banaction = "iptables-ipset[type=allports]";
      findtime = "10m";
      bantime = "1d";
    }
    // settings;
in {
  systemd.tmpfiles.rules = [
    "d /var/log/caddy 0750 1001 1001 -" # Caddy's runAsUser
    # fail2ban refuses to start at all (every jail, sshd included) if a
    # logpath is missing, so make sure it exists before Caddy first writes.
    "f ${logpath} 0600 1001 1001 -"
  ];

  services.fail2ban = {
    extraPackages = [pkgs.ipset];

    # Repeat offenders: 1d, 2d, 4d, ... capped at 90d, counted across jails.
    bantime-increment = {
      enable = true;
      maxtime = "90d";
      overalljails = true;
    };
    # Keep ban history at least as long as the cap, so escalation and restored
    # bans survive restarts and the nightly reboot (default purge is 1d).
    daemonSettings.Definition.dbpurgeage = "90d";

    jails = {
      # Paths that are never legitimate on the other vhosts. Deliberately not
      # `*.php`: Nextcloud serves index.php, remote.php, ocs/v2.php.
      caddy-scanner = {
        settings = jail {maxretry = 2;};
        filter.Definition = {
          inherit datepattern;
          # Nextcloud (synced files) and Forgejo (repo browsing) serve user
          # paths, which can contain .env or .git/. Scanners hit every vhost,
          # so skipping these two loses little.
          ignoreregex = ''"host":"(?:cloud|git)\.nelyah\.eu"'';
          # `%%` because fail2ban configs are interpolated (ConfigParser).
          failregex = requestPrefix + ''.*"uri":"[^"]*(?i:/\.env|/\.git/|/wp-(?:admin|login|content|includes)|/xmlrpc\.php|phpinfo|/\.aws|/server-status|/cgi-bin/|\.\.%%2f|%%2e%%2e)'';
        };
      };

      # Clients that keep hitting Caddy's rate_limit zones.
      caddy-ratelimit = {
        settings = jail {maxretry = 20;};
        filter.Definition = {
          inherit datepattern;
          failregex = requestPrefix + ''.*"status":429\b'';
        };
      };
    };
  };
}
