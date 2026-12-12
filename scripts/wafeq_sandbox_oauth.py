"""One-time Wafeq sandbox OAuth proof. No database, invoice or token persistence."""
import base64
import getpass
import hashlib
import hmac
import json
import re
import secrets
import time
import urllib.error
import urllib.parse
import urllib.request
import webbrowser
from http.server import BaseHTTPRequestHandler, HTTPServer

CALLBACK = "http://localhost:8765/wafeq/callback"
AUTHORIZE = "https://einvoicing.wafeq.com/sandbox/oauth/authorize"
TOKEN = "https://einvoicing.wafeq.com/sandbox/oauth/token"
SCOPE = "invoices:read"


def challenge(verifier):
    return base64.urlsafe_b64encode(hashlib.sha256(verifier.encode("ascii")).digest()).decode("ascii").rstrip("=")


def authorization_url(client_id, state, verifier, external_id):
    return AUTHORIZE + "?" + urllib.parse.urlencode({
        "response_type": "code", "client_id": client_id,
        "redirect_uri": CALLBACK, "scope": SCOPE,
        "state": state, "code_challenge": challenge(verifier),
        "code_challenge_method": "S256",
        "grant_label": "Al Maskan ERP sandbox test",
        "external_id": external_id,
    })


def parse_callback(path, expected_state):
    parsed = urllib.parse.urlsplit(path)
    if parsed.path != "/wafeq/callback" or parsed.scheme or parsed.netloc:
        return None
    try:
        query = urllib.parse.parse_qs(parsed.query, keep_blank_values=True, max_num_fields=20)
    except ValueError:
        return None
    states = query.get("state", [])
    if len(states) != 1 or not hmac.compare_digest(states[0].encode("utf-8"), expected_state.encode("ascii")):
        return None
    if "error" in query:
        return ("denied", "")
    codes = query.get("code", [])
    if len(codes) != 1 or not codes[0] or len(codes[0]) > 4096:
        return None
    return ("code", codes[0])


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def exchange(client_id, client_secret, code, verifier, external_id):
    payload = urllib.parse.urlencode({
        "grant_type": "authorization_code", "client_id": client_id,
        "client_secret": client_secret, "code": code,
        "redirect_uri": CALLBACK, "code_verifier": verifier,
    }).encode("ascii")
    request = urllib.request.Request(TOKEN, data=payload, method="POST", headers={
        "Content-Type": "application/x-www-form-urlencoded",
        "Accept": "application/json",
    })
    # No automatic retry or redirect: a code can be exchanged only once.
    with urllib.request.build_opener(NoRedirect()).open(request, timeout=30) as response:
        raw = response.read(65537)
    if len(raw) > 65536:
        raise ValueError("Unexpected token response size")
    data = json.loads(raw)
    if not isinstance(data, dict):
        raise ValueError("Unexpected token response")
    if not str(data.get("access_token", "")).startswith("wat_test_"):
        raise ValueError("Non-sandbox or missing access token")
    if not isinstance(data.get("refresh_token"), str) or not data["refresh_token"]:
        raise ValueError("Missing refresh token")
    if not str(data.get("taxpayer_id", "")).startswith("txpay_") or not str(data.get("grant_id", "")).startswith("tgr_"):
        raise ValueError("Missing taxpayer or grant identity")
    if data.get("external_id") != external_id:
        raise ValueError("Connection identity mismatch")
    if not re.fullmatch(r"1[0-9]{9}", str(data.get("tin", ""))):
        raise ValueError("Invalid sandbox TIN")
    # Return only confirmation, never credentials or private taxpayer data.
    return True


def main():
    print("Wafeq SANDBOX only. Use a fictional test taxpayer, not real company data.")
    print("Register this exact callback in the sandbox developer settings:")
    print(CALLBACK)
    client_id = input("Sandbox OAuth client ID: ").strip()
    if not re.fullmatch(r"ocl_[A-Za-z0-9_-]+", client_id):
        print("Invalid client ID format. Copy it from Sandbox Developer Settings.")
        return 1
    client_secret = getpass.getpass("Sandbox client secret (hidden): ").strip()
    if not client_secret:
        print("Client secret required.")
        return 1
    state = secrets.token_urlsafe(32)
    verifier = secrets.token_urlsafe(64)
    external_id = "almaskan-sandbox-" + secrets.token_hex(12)
    result = None

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, format, *args):
            # Suppress callback URL, including authorization code.
            pass

        def do_GET(self):
            nonlocal result
            parsed = parse_callback(self.path, state)
            if parsed is None or result is not None:
                status, message = 400, "Invalid or expired callback."
            else:
                result = parsed
                status, message = 200, "Authorization response received. Return to your terminal."
            body = message.encode("utf-8")
            self.send_response(status)
            self.send_header("Content-Type", "text/plain; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.send_header("Referrer-Policy", "no-referrer")
            self.end_headers()
            self.wfile.write(body)

    try:
        with HTTPServer(("127.0.0.1", 8765), Handler) as server:
            server.timeout = 1
            if not webbrowser.open(authorization_url(client_id, state, verifier, external_id)):
                print("Browser could not open. Run again with a default browser configured.")
                return 1
            print("Approve the app in your browser using a fictional sandbox taxpayer.")
            deadline = time.monotonic() + 600
            while result is None and time.monotonic() < deadline:
                server.handle_request()
        if result is None or result[0] != "code":
            print("Authorization was declined or timed out. Run again for a fresh attempt.")
            return 1
        if exchange(client_id, client_secret, result[1], verifier, external_id):
            print("WAFEQ_SANDBOX_OAUTH_PASS")
            print("Sandbox taxpayer grant verified. No tokens saved, no invoices submitted.")
            print("This is a local proof, not a persistent ERP connection. Remove the test grant in the portal when finished.")
            return 0
    except urllib.error.HTTPError as exc:
        print("Token exchange failed (HTTP %s). Check sandbox settings; do not reuse the authorization code." % exc.code)
    except (OSError, ValueError, TypeError):
        print("Sandbox connection failed. Check port 8765, callback registration, network and sandbox credentials.")
    except KeyboardInterrupt:
        print("\nCancelled.")
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
