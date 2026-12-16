"""
How each service is reachable from outside, read from the repo's Caddyfile.

Only the snippets the Caddyfile uses for gating are understood; a site importing
none of them counts as public, so an unknown gate overstates exposure, never hides it.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from enum import Enum
from pathlib import Path
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from ..controllers.helmfile import HelmRelease

CADDYFILE = Path("k8s") / "caddy" / "config" / "Caddyfile"

# Quoted strings may hold braces (the JSON in nelyah.eu's `respond`).
_QUOTED = re.compile(r"`[^`]*`|\"[^\"]*\"")
# Upstreams are `<service>.<namespace>.svc.<cluster domain>`.
_UPSTREAM = re.compile(r"^https?://([^.:/]+)\.([^.:/]+)\.svc\.")


class Snippet(Enum):
    RESTRICT_TO_LAN = "restrict_to_lan"
    SSO = "sso_if_not_whitelist"
    GEO_EUROPE = "geo_allow_europe"
    GEO_EU_AND_NA = "geo_allow_eu_and_na"
    GEO_NORTH_AMERICA = "geo_allow_north_america"
    GEO_CUSTOM = "geo_allow"


class Access(Enum):
    """Who can reach a site; LAN and tailnet clients always can."""

    PUBLIC = "public"
    PUBLIC_PARTLY_GATED = "public, some paths gated"
    SSO = "SSO"
    TAILNET = "tailnet only"
    INTERNAL = "internal"


@dataclass(frozen=True)
class Upstream:
    service: str
    namespace: str


@dataclass
class Site:
    addresses: list[str]
    # Snippets imported directly in the site block, and inside a nested matcher/route.
    imports: set[Snippet] = field(default_factory=set[Snippet])
    nested_imports: set[Snippet] = field(default_factory=set[Snippet])
    upstreams: list[Upstream] = field(default_factory=list[Upstream])

    @property
    def access(self) -> Access:
        gates = {Snippet.RESTRICT_TO_LAN, Snippet.SSO}
        match self.imports & gates, self.nested_imports & gates:
            case top, _ if Snippet.RESTRICT_TO_LAN in top:
                return Access.TAILNET
            case top, _ if Snippet.SSO in top:
                return Access.SSO
            case _, nested if nested:
                return Access.PUBLIC_PARTLY_GATED
            case _:
                return Access.PUBLIC

    @property
    def geo(self) -> str:
        """Countries allowed from the internet; `-` when the internet is blocked anyway."""
        if self.access is Access.TAILNET:
            return "-"
        top = sorted(filter(None, map(_geo_label, self.imports)))
        if top:
            return top[0]
        nested = sorted(filter(None, map(_geo_label, self.nested_imports)))
        return f"{nested[0]} (some paths)" if nested else "worldwide"


def _geo_label(snippet: Snippet) -> str:
    match snippet:
        case Snippet.GEO_EUROPE:
            return "Europe"
        case Snippet.GEO_EU_AND_NA:
            return "EU+NA"
        case Snippet.GEO_NORTH_AMERICA:
            return "NA"
        case Snippet.GEO_CUSTOM:
            return "custom"
        case _:
            return ""


def _site_addresses(header: str) -> list[str]:
    """Addresses of a top-level block, or [] for global options and snippets."""
    if not header or header.startswith("("):
        return []
    addresses = [a for a in re.split(r"[,\s]+", header) if a]
    # The bare `http://` catch-all serves nothing.
    return [a for a in addresses if a not in {"http://", "https://"}]


def parse_caddyfile(text: str) -> list[Site]:
    """Sites with their gating snippets and Kubernetes upstreams."""
    sites: list[Site] = []
    site: Site | None = None
    depth = 0
    for raw_line in text.splitlines():
        line = _QUOTED.sub('""', raw_line).strip()
        if not line or line.startswith("#"):
            continue
        tokens = line.split()
        if depth == 0 and line.endswith("{"):
            addresses = _site_addresses(line[:-1].strip())
            site = Site(addresses) if addresses else None
            if site:
                sites.append(site)
        elif site and depth >= 1:
            _parse_directive(site, tokens, nested=depth > 1)
        depth += line.count("{") - line.count("}")
        if depth == 0:
            site = None
    return sites


def _parse_directive(site: Site, tokens: list[str], *, nested: bool) -> None:
    match tokens:
        case ["import", name, *_] if name in {s.value for s in Snippet}:
            (site.nested_imports if nested else site.imports).add(Snippet(name))
        case ["reverse_proxy", *targets]:
            for target in targets:
                found = _UPSTREAM.match(target)
                if found:
                    site.upstreams.append(Upstream(found.group(1), found.group(2)))
        case _:
            pass


def load_sites(repo_root: str) -> list[Site]:
    """Sites in the repo's Caddyfile; [] when it does not exist."""
    path = Path(repo_root) / CADDYFILE
    return parse_caddyfile(path.read_text()) if path.exists() else []


@dataclass
class ServiceSites:
    """A helmfile release (or an unknown upstream namespace) and the sites routing to it."""

    name: str
    namespace: str
    sites: list[Site] = field(default_factory=list[Site])


def _release_for(upstream: Upstream, releases: list[HelmRelease]) -> HelmRelease | None:
    """The release serving an upstream: same name, else the namespace's namesake or first."""
    in_namespace = [r for r in releases if r.namespace == upstream.namespace]
    for name in (upstream.service, upstream.namespace):
        match = next((r for r in in_namespace if r.name == name), None)
        if match:
            return match
    return in_namespace[0] if in_namespace else None


def group_sites(releases: list[HelmRelease], sites: list[Site]) -> list[ServiceSites]:
    """Every release with its sites, plus upstream namespaces no release matches."""
    services = {r.name: ServiceSites(r.name, r.namespace) for r in releases}
    for site in sites:
        for upstream in site.upstreams:
            release = _release_for(upstream, releases)
            name = release.name if release else upstream.namespace
            service = services.setdefault(name, ServiceSites(name, upstream.namespace))
            if site not in service.sites:
                service.sites.append(site)
    return sorted(services.values(), key=lambda service: service.name)
