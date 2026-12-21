"""Prepare an explicit static hosting bundle, without deploying anything."""
import hashlib
import json
import re
import sys
from pathlib import Path

HEADERS="""/*
  X-Content-Type-Options: nosniff
  X-Frame-Options: DENY
  Referrer-Policy: strict-origin-when-cross-origin
  Permissions-Policy: camera=(), microphone=(), geolocation=()
  X-Robots-Tag: noindex, nofollow
/
  Cache-Control: no-cache, must-revalidate
/erp-release.json
  Cache-Control: no-cache, must-revalidate
/index.html
  Cache-Control: no-cache, must-revalidate
/flutter_bootstrap.js
  Cache-Control: no-cache, must-revalidate
/flutter_service_worker.js
  Cache-Control: no-cache, must-revalidate
/main.dart.js
  Cache-Control: no-cache, must-revalidate
"""
# Keep CSP separate until actual Flutter renderer, fonts, Auth and PDF flows
# have been checked in a hosted browser. No permissive wildcard CSP implied.
def prepare(root, target, commit):
    if target not in {"staging","staging-operator","production","operator","demo"}:
        raise ValueError("Explicit hosting target required")
    if not re.fullmatch(r"[0-9a-f]{40}",commit):
        raise ValueError("Full commit required")
    root=Path(root)
    if not root.is_dir() or root.is_symlink():
        raise ValueError("Build folder missing")
    for name in ("index.html","flutter_bootstrap.js","main.dart.js"):
        if not (root/name).is_file() or not (root/name).stat().st_size:
            raise ValueError("Incomplete web build")
    # Flutter includes renderer source maps and a local build stamp. Strip
    # only these known generated files from the release tree; other maps
    # and hidden files still cause a refusal.
    for p in root.rglob("*"):
        if p.is_symlink():
            raise ValueError("Symlink in build")
    for p in root.rglob("*.map"):
        if p.is_file() and p.relative_to(root).parts[0]=="canvaskit":
            p.unlink()
    stamp=root/".last_build_id"
    if stamp.is_file():stamp.unlink()
    for p in root.rglob("*"):
        if p.is_symlink():
            raise ValueError("Symlink in build")
        if p.is_file() and (p.name.startswith(".env") or p.suffix.lower() in {".pem",".key",".p12",".sql",".map",".bak"} or p.name in {"_worker.js","_routes.json"}):
            raise ValueError("Unexpected sensitive or executable hosting file")
    (root/"_headers").write_text(HEADERS,encoding="utf-8")
    # No customer data, build credentials or external URLs in the manifest.
    entries={}
    for p in sorted(root.rglob("*")):
        if p.is_file() and p.name!="erp-release.json":
            relative=p.relative_to(root).as_posix()
            if relative.startswith(".") or any(part.startswith(".") for part in p.relative_to(root).parts):
                raise ValueError("Unexpected hidden file")
            entries[relative]=hashlib.sha256(p.read_bytes()).hexdigest()
    result={"schema":1,"target":target,"commit":commit,"files":entries}
    (root/"erp-release.json").write_text(json.dumps(result,sort_keys=True,separators=(",",":")),encoding="utf-8")
    return result

if __name__=="__main__":
    try:
        if len(sys.argv)!=4: raise ValueError("Usage: root target commit")
        report=prepare(sys.argv[1],sys.argv[2],sys.argv[3])
        print("M25_WEB_PACKAGE_READY",report["target"],len(report["files"]))
    except ValueError as error:
        raise SystemExit("Hosting package refused: "+str(error))
    except OSError:
        raise SystemExit("Hosting package refused: filesystem error")
