"""Resolve one old URL using the adjacent private routes.json. No network or writes."""
import argparse
import json
import re
from pathlib import Path
from urllib.parse import unquote, urlsplit


def safe_path(value):
    if not isinstance(value, str) or not value.startswith("/") or value.startswith("//"):
        return False
    decoded = unquote(value)
    return (not decoded.startswith("//") and "\\" not in decoded and "#" not in value
            and not any(ord(c) < 32 or ord(c) == 127 for c in decoded)
            and not any(s in (".", "..") for s in decoded.split("?")[0].split("/")))


def web_origin(value):
    parts = urlsplit(value)
    if (parts.scheme not in ("http", "https") or not parts.hostname or parts.username is not None
            or parts.password is not None or parts.path not in ("", "/") or parts.fragment or parts.query
            or any(c.isspace() or c == "\\" for c in value)):
        raise ValueError("Supply an HTTP(S) site origin")
    _ = parts.port
    return value.rstrip("/")


def host_key(parts):
    default = {"http": 80, "https": 443}.get(parts.scheme)
    return parts.hostname, None if parts.port == default else parts.port


def canonical_path(path):
    path = path.removesuffix("/")
    # Rails recognizes /t/ID/POST before /t/SLUG/ID, including numeric slugs.
    if path.startswith("/t/"):
        match = re.fullmatch(r"/t/([0-9]+)(?:/([0-9]+|last))?", path)
        if not match:
            match = re.fullmatch(r"/t/(?!external_id/|id_for/)[^/.?#]+/([0-9]+)(?:/([0-9]+|last))?", path)
        if match:
            topic, suffix = match.groups()
            return "/t/" + topic + ("/" + suffix if suffix else "")
    elif path.startswith("/c/") and "/l/" not in path:
        match = re.fullmatch(r"/c/(?:[^/.?#]+/)*([0-9]+)", path)
        if match:
            return "/c/" + match[1]
    elif match := re.fullmatch(r"/p/([0-9]+)(?:/[0-9]+)?", path):
        return "/p/" + match[1]
    elif match := re.fullmatch(r"/tag/[^/.?#]+/([0-9]+)", path):
        return "/tag/" + (match[1].lstrip("0") or "0")
    elif match := re.fullmatch(r"/(users|groups)/([^/?#]+)", path):
        return "/" + match[1][0] + "/" + match[2]
    elif match := re.fullmatch(r"/badges/([0-9]+)(?:/[^/.?#]+)?", path):
        return "/badges/" + match[1]
    return path


class RedirectRouter:
    def __init__(self, routes, destination=None):
        self.namespace = "/" + routes["namespace"]
        self.source_host = host_key(urlsplit(routes["source_origin"]))
        self.destination = web_origin(destination or routes["destination_origin"])
        if host_key(urlsplit(self.destination)) == self.source_host:
            raise ValueError("Use a different destination host")
        self.paths = set(routes["paths"])
        self.exact = routes["exact"]
        self.last = routes["last_topics"]
        self.short_posts = routes["short_posts"]
        self.tag_names = routes["tag_names"]
        self.occupied_tag_ids = set(routes["occupied_tag_ids"])
        self.profiles = {}
        for path in self.paths:
            if path.startswith(("/u/", "/g/")):
                name = unquote(path).lower()
                if name in self.profiles and self.profiles[name] != path:
                    self.profiles[name] = None
                else:
                    self.profiles[name] = path

    def resolve(self, url):
        parts = urlsplit(url)
        if (parts.scheme not in ("http", "https") or parts.username is not None or host_key(parts) != self.source_host
                or not safe_path(parts.path or "/")):
            return "unmapped"
        path = parts.path or "/"
        key = path + ("?" + parts.query if parts.query else "")
        if key in self.exact:
            target = self.exact[key]
            return self.destination + target if target.startswith("/") else target
        if parts.query and not (path.startswith(("/t/", "/p/")) and re.fullmatch(r"u=[%\w.-]+", parts.query)):
            return "unmapped"
        original = path.removesuffix("/")
        path = canonical_path(path)
        if match := re.fullmatch(r"/t/([0-9]+)/last", path):
            mapped = self.last.get(match[1])
            return f"{self.destination}/t/{mapped}/last" if mapped else "unmapped"
        if path.startswith("/p/"):
            path = self.short_posts.get(path[3:])
        elif re.fullmatch(r"/tag/[^/?#]+", original):
            name = original[5:]
            if re.search(r"\.(rss|json|html|atom|xml|md)$", unquote(name), re.I):
                return "unmapped"
            numeric_id = name.lstrip("0") or "0"
            if numeric_id in self.occupied_tag_ids and re.fullmatch(r"[0-9]+", name):
                path = "/tag/" + numeric_id
            else:
                path = self.tag_names.get(name)
        elif path.startswith(("/u/", "/g/")) and path not in self.paths:
            path = self.profiles.get(unquote(path).lower())
        return self.destination + self.namespace + path if path in self.paths else "unmapped"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("url", help="Original absolute HTTP(S) URL")
    parser.add_argument("--destination", help="Destination origin to use for relative paths")
    args = parser.parse_args()
    routes = json.loads(Path(__file__).with_name("routes.json").read_text())
    print(RedirectRouter(routes, args.destination).resolve(args.url))
