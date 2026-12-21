"""M32: read only a synthetic signup confirmation from local Mailpit.
No hosted endpoint, service key, real address, or token logging.
"""
from html.parser import HTMLParser
import re
import time
import urllib.error
import urllib.parse
import urllib.request

LOCAL_API = {"http://127.0.0.1:54321", "http://localhost:54321"}
MAILPIT = "http://127.0.0.1:54324"
APPLICANT = re.compile(r"erp-applicant-[0-9a-f]{12}@example\.com\Z")


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


class Links(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.links = []

    def handle_starttag(self, tag, attrs):
        if tag == "a":
            self.links.extend(v for k, v in attrs if k == "href" and v)


def signup_hash(html, api_base):
    if api_base not in LOCAL_API:
        raise ValueError("Local API required")
    parser = Links()
    parser.feed(html)
    candidates = set()
    for href in parser.links:
        p = urllib.parse.urlsplit(href)
        if f"{p.scheme}://{p.netloc}" not in LOCAL_API or p.path != "/auth/v1/verify" or p.fragment:
            continue
        q = urllib.parse.parse_qs(p.query)
        tokens = q.get("token", [])
        if q.get("type") == ["signup"] and len(tokens) == 1 and re.fullmatch(r"[A-Za-z0-9_-]{20,256}", tokens[0]):
            candidates.add(tokens[0])
    if len(candidates) != 1:
        raise ValueError("Expected exactly one local signup confirmation")
    return candidates.pop()


def wait_for_signup_hash(email, api_base, timeout=30):
    if not APPLICANT.fullmatch(email) or api_base not in LOCAL_API:
        raise ValueError("Synthetic local signup only")
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())
    url = MAILPIT + "/view/latest.html?" + urllib.parse.urlencode({"query": "to:" + email})
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            with opener.open(url, timeout=5) as response:
                html = response.read(262145)
            if len(html) > 262144:
                raise ValueError("Unexpectedly large test email")
            return signup_hash(html.decode("utf-8"), api_base)
        except urllib.error.HTTPError as exc:
            if exc.code != 404:
                raise
        time.sleep(1)
    raise RuntimeError("Synthetic signup confirmation email not received")
