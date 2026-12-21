"""Read-only anonymous access-denial probe. Not authenticated staging acceptance."""
import argparse
import ipaddress
import re
import urllib.error
import urllib.request
from urllib.parse import urlsplit

PATHS = ("/", "/index.html", "/main.dart.js", "/flutter_bootstrap.js",
         "/flutter_service_worker.js", "/erp-release.json", "/assets/AssetManifest.bin.json")
HOST = re.compile(r"(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{1,62}")
ACCESS_HOST = re.compile(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.cloudflareaccess\.com")


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def origin(value):
    if not isinstance(value, str):
        raise ValueError("HTTPS origin required")
    u = urlsplit(value)
    host = u.hostname or ""
    if (u.scheme != "https" or not HOST.fullmatch(host) or u.netloc != host
            or u.path not in ("", "/") or u.query or u.fragment):
        raise ValueError("HTTPS public DNS origin required")
    try:
        ipaddress.ip_address(host)
    except ValueError:
        pass
    else:
        raise ValueError("IP address not permitted")
    return "https://" + host


def denied(status, location, access_host):
    if status in (401, 403):
        # Denial is evidence of no anonymous access to this path, not proof
        # of an Access policy or of authorized-user availability.
        return True
    if status not in (301, 302, 303, 307, 308) or not isinstance(location, str):
        return False
    u = urlsplit(location)
    return (u.scheme == "https" and u.netloc == access_host
            and u.path.startswith("/cdn-cgi/access/login/") and not u.fragment)


def check(origins, access_host, opener=None):
    if not isinstance(access_host, str) or not ACCESS_HOST.fullmatch(access_host):
        raise ValueError("Exact approved Cloudflare Access team hostname required")
    if not isinstance(origins, (tuple, list)) or not 2 <= len(origins) <= 20:
        raise ValueError("Supply both staging origins and any aliases")
    urls = [origin(x) for x in origins]
    if len(urls) != len(set(urls)):
        raise ValueError("Customer and operator origins must differ")
    if any(url.endswith("://" + access_host) for url in urls):
        raise ValueError("An Access team login origin is not a staging origin")
    opener = opener or urllib.request.build_opener(
        urllib.request.ProxyHandler({}), NoRedirect())
    for url in urls:
        for path in PATHS:
            request = urllib.request.Request(url + path, method="GET",
                headers={"User-Agent":"InfitBooks-private-staging-check/1",
                         "Cache-Control":"no-cache"})
            try:
                response = opener.open(request, timeout=15)
            except urllib.error.HTTPError as error:
                response = error
            with response:
                if not denied(response.status, response.headers.get("Location"), access_host):
                    raise ValueError("Anonymous access was not denied on every required path")
    return {"origins_checked":len(urls),"paths_per_origin":len(PATHS),
            "anonymous_access_denied":True,"authenticated_acceptance":False}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--access-host",required=True)
    p.add_argument("--origin", action="append", required=True,
                   help="Repeat for both private staging targets and all reachable aliases")
    args=p.parse_args()
    try:
        result=check(args.origin,args.access_host)
    except (ValueError, OSError, TypeError):
        raise SystemExit("STAGING_ACCESS_BLOCKED: verify every alias and path privately.")
    print("STAGING_ANONYMOUS_DENIAL_PASS:",result["origins_checked"],"origins;",
          result["paths_per_origin"],"paths each. Authenticated acceptance still required.")


if __name__=="__main__":
    main()
