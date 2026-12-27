"""Tests for reading service exposure from the Caddyfile."""

# ruff: noqa: PT009

import unittest
from typing import override

from svc.controllers.helmfile import HelmRelease
from svc.core.exposure import Access, Upstream, group_sites, parse_caddyfile

CADDYFILE = """
{
	servers {
		trusted_proxies static private_ranges
	}
}

(restrict_to_lan) {
	respond "Access Denied" 403
}

open.example.com, www.example.com {
	import access_log
	import geo_allow_europe
	reverse_proxy http://web.app.svc.k8s.example.com
}

sso.example.com {
	import geo_allow_eu_and_na
	import sso_if_not_whitelist
	reverse_proxy http://grafana.monitoring.svc.k8s.example.com
}

lan.example.com {
	import restrict_to_lan
	reverse_proxy http://sonarr.media.svc.k8s.example.com
}

partial.example.com {
	@admin path /admin /admin/*
	route @admin {
		import sso_if_not_whitelist
	}
	handle {
		import geo_allow_eu_and_na
		reverse_proxy http://tool.tool.svc.k8s.example.com
	}
}

example.com {
	respond /.well-known/x `{"a": {"b": "c"}}`
	respond * "Not Found" 404 {
		close
	}
}

http:// {
	respond 404
}
"""


class ParseCaddyfileTests(unittest.TestCase):
    @override
    def setUp(self) -> None:
        self.sites = {site.addresses[0]: site for site in parse_caddyfile(CADDYFILE)}

    def test_skips_global_options_snippets_and_catch_all(self) -> None:
        self.assertEqual(
            sorted(self.sites),
            [
                "example.com",
                "lan.example.com",
                "open.example.com",
                "partial.example.com",
                "sso.example.com",
            ],
        )

    def test_public_site(self) -> None:
        site = self.sites["open.example.com"]
        self.assertEqual(site.addresses, ["open.example.com", "www.example.com"])
        self.assertIs(site.access, Access.PUBLIC)
        self.assertEqual(site.geo, "Europe")
        self.assertEqual(site.upstreams, [Upstream("web", "app")])

    def test_sso_site(self) -> None:
        site = self.sites["sso.example.com"]
        self.assertIs(site.access, Access.SSO)
        self.assertEqual(site.geo, "EU+NA")

    def test_tailnet_site_has_no_geo(self) -> None:
        site = self.sites["lan.example.com"]
        self.assertIs(site.access, Access.TAILNET)
        self.assertEqual(site.geo, "-")

    def test_gates_inside_routes_only_cover_some_paths(self) -> None:
        site = self.sites["partial.example.com"]
        self.assertIs(site.access, Access.PUBLIC_PARTLY_GATED)
        self.assertEqual(site.geo, "EU+NA (some paths)")
        self.assertEqual(site.upstreams, [Upstream("tool", "tool")])

    def test_braces_in_quoted_strings_do_not_change_depth(self) -> None:
        site = self.sites["example.com"]
        self.assertEqual(site.upstreams, [])
        self.assertIs(site.access, Access.PUBLIC)


class GroupSitesTests(unittest.TestCase):
    def test_sites_join_releases_by_namespace(self) -> None:
        releases = [
            HelmRelease("pocketid", "pocketid"),
            HelmRelease("tinyauth", "pocketid"),
            HelmRelease("jellyfin", "jellyfin"),
            HelmRelease("plugin", "kube-system"),
        ]
        sites = parse_caddyfile(
            """
pocketid.example.com {
	reverse_proxy http://pocketid.pocketid.svc.k8s.example.com
}
tinyauth.example.com {
	reverse_proxy http://tinyauth.pocketid.svc.k8s.example.com
}
sonarr.example.com {
	reverse_proxy http://sonarr.jellyfin.svc.k8s.example.com
}
orphan.example.com {
	reverse_proxy http://thing.elsewhere.svc.k8s.example.com
}
"""
        )
        grouped = {
            service.name: [site.addresses[0] for site in service.sites]
            for service in group_sites(releases, sites)
        }
        self.assertEqual(
            grouped,
            {
                "elsewhere": ["orphan.example.com"],
                "jellyfin": ["sonarr.example.com"],
                "plugin": [],
                "pocketid": ["pocketid.example.com"],
                "tinyauth": ["tinyauth.example.com"],
            },
        )


if __name__ == "__main__":
    unittest.main()
