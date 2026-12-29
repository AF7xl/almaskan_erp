"""Owner-local Windows-only rehearsal using a PowerShell/.NET hosted probe.

The reviewed launcher prompts locally and sends credentials through an anonymous
process pipe, never command arguments, environment variables or persistent files.
No automatic fallback to this transport; the original owner runner is unchanged.
"""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

from m63_cloudflare_staging import ALIAS, ORIGIN, PATHS, Transport
from m63_owner_live_rehearsal import ACCOUNT, ORIGINAL, PROJECT, owner_lock, rehearse
from m63_release_transaction import require

CONFIRM = "VERIFY MAINTENANCE ONLY"


def credential_input(stream):
    raw = stream.readline(16385)
    require(len(raw) <= 16384, "Credential envelope too large")
    data = json.loads(raw)
    require(isinstance(data, dict) and set(data) == {"confirmation", "pages", "id", "secret"},
            "Invalid credential envelope")
    require(data["confirmation"] == CONFIRM, "Owner confirmation missing")
    for k in ("pages", "id", "secret"):
        require(isinstance(data[k], str) and re.fullmatch(r"[!-~]{1,512}", data[k]),
                "Invalid scoped credential format")
    require(re.fullmatch(r"[0-9a-f]{32}\.access", data["id"]), "Invalid Access Client ID format")
    return data["pages"], data["id"], data["secret"]


class WindowsTransport(Transport):
    """Same API/rollback code; only protected hosted GET requests use .NET."""
    def __init__(self, account, token, access_id, access_secret, wrangler, powershell, worker):
        super().__init__(account, token, access_id, access_secret, wrangler)
        self.powershell, self.worker = Path(powershell), Path(worker)
        require(all(p.is_absolute() and p.is_file() for p in (self.powershell, self.worker)),
                "Reviewed Windows PowerShell and probe required")

    def fetch(self, origin, path, authenticated):
        require(origin == ORIGIN or ALIAS.fullmatch(origin), "Refuse unknown origin")
        require(path == "/" or path in ("/" + p for p in PATHS), "Unexpected smoke path")
        require(type(authenticated) is bool, "Invalid probe mode")
        payload = {"origin":origin, "path":path, "authenticated":authenticated}
        if authenticated:
            payload.update({"id":self.access_id, "secret":self.access_secret})
        # The child receives only Access credentials, and only for authenticated GETs.
        # No Pages API token, inherited credential overrides, or credentials in argv.
        env = {k:os.environ[k] for k in ("SYSTEMROOT","WINDIR","PATH","TEMP","TMP","USERPROFILE","LOCALAPPDATA","APPDATA") if k in os.environ}
        # Respect a deliberate process-only RemoteSigned setting chosen by the
        # owner launcher; do not change machine policy or accept Bypass.
        if os.environ.get("PSExecutionPolicyPreference", "").lower() == "remotesigned":
            env["PSExecutionPolicyPreference"] = "RemoteSigned"
        result = subprocess.run([str(self.powershell), "-NoLogo", "-NoProfile", "-NonInteractive",
                                 "-File", str(self.worker), "-Probe"],
                                input=json.dumps(payload), text=True, capture_output=True,
                                env=env, timeout=45)
        require(result.returncode == 0 and len(result.stdout) <= 32768,
                "Windows hosted probe did not confirm")
        response = json.loads(result.stdout)
        require(isinstance(response, dict) and set(response) == {"status","location","digest"},
                "Invalid Windows probe response")
        status, location, digest = response["status"], response["location"], response["digest"]
        require(type(status) is int and 100 <= status <= 599, "Invalid HTTP status")
        require(location is None or isinstance(location, str) and len(location)<=16384,
                "Invalid redirect response")
        if authenticated and status == 200:
            require(location is None and isinstance(digest,str) and re.fullmatch("[0-9a-f]{64}",digest),
                    "Missing hosted digest")
        else:
            require(digest is None, "Unexpected hosted digest")
        if authenticated and status != 200:
            print("Authenticated hosted probe:", status, path, flush=True)
        return status, location, digest


def run(wrangler, output, credentials, powershell, worker):
    require(not output.exists(), "Output already exists; choose a new filename")
    report = {"scope":"synthetic_live_provider_only","project":PROJECT,
              "original_deployment":ORIGINAL,"production_activation":False,
              "transport":"windows_dotnet","pass":False}
    try:
        with owner_lock(), tempfile.TemporaryDirectory(prefix="infit-m63-") as tmp:
            t=WindowsTransport(ACCOUNT,*credentials,wrangler,powershell,worker)
            rehearse(t,Path(tmp),report)
        report["pass"]=True
    except Exception as e:
        # No raw exception messages, request URLs, redirect cookies or provider bodies.
        report["error_type"]=type(e).__name__
        report["requires_manual_review"]=True
    finally:
        with output.open("x",encoding="utf-8") as f:
            json.dump(report,f,indent=2)
        print("Revoke both temporary credentials now. Result:", output, flush=True)
    return 0 if report["pass"] else 1


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--wrangler",type=Path,required=True)
    parser.add_argument("--output",type=Path,required=True)
    args=parser.parse_args()
    require(os.name=="nt" and not sys.stdin.isatty(),"Use the reviewed Windows PowerShell launcher")
    require(args.wrangler.is_absolute() and args.wrangler.is_file(),"Reviewed absolute Wrangler required")
    require(not args.output.exists(),"Output already exists")
    credentials=credential_input(sys.stdin)
    ps=Path(os.environ["SYSTEMROOT"])/"System32"/"WindowsPowerShell"/"v1.0"/"powershell.exe"
    return run(args.wrangler,args.output,credentials,ps,Path(__file__).with_suffix(".ps1").resolve())


if __name__=="__main__":
    try:
        sys.exit(main())
    except Exception:
        print("Windows rehearsal could not start; no deployment authorized by this error.",file=sys.stderr)
        sys.exit(1)
