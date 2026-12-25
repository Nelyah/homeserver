# Shared site values used by the independent host modules.
{
  domain = "nelyah.eu",
  lan = "enp1s0",
  cluster = {
    domainName = "k8s.%{domain}",
    serviceCidr = "10.43.0.0/16",
    dns = "10.43.0.10",
  },
  owner = "chloe",
  data = "/data",
  backup = "/data2",
  repo = "%{data}/homeserver",
  secrets = "/var/lib/secrets",
  vault = "https://vault.%{domain}",
  k3s = "/usr/local/bin/k3s",
  svc = "/usr/local/bin/svc",
}
