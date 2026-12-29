"""Verify an immutable web release directory before promotion or rollback."""
import hashlib
import json
import re
import sys
from pathlib import Path

def verify(root,target,commit):
    root=Path(root)
    if target not in {"staging","staging-operator","production","operator","demo"} or not re.fullmatch(r"[a-f0-9]{40}",commit):
        raise ValueError("Invalid approved release identity")
    if not root.is_dir() or root.is_symlink():
        raise ValueError("Invalid release directory")
    manifest=root/"erp-release.json"
    if manifest.is_symlink() or not manifest.is_file() or manifest.stat().st_size>2000000:
        raise ValueError("Invalid manifest")
    data=json.loads(manifest.read_text(encoding="utf-8"))
    if not isinstance(data,dict) or set(data)!={"schema","target","commit","files"} or data["schema"]!=1 or data["target"]!=target or data["commit"]!=commit:
        raise ValueError("Release identity mismatch")
    expected=data["files"]
    if not isinstance(expected,dict) or not {"index.html","main.dart.js","flutter_bootstrap.js","_headers"}<=set(expected):
        raise ValueError("Incomplete manifest")
    actual={}
    for p in sorted(root.rglob("*")):
        if p.is_symlink():raise ValueError("Symlink in release")
        if p.is_file() and p!=manifest:
            name=p.relative_to(root).as_posix()
            if any(part.startswith(".") for part in p.relative_to(root).parts):
                raise ValueError("Hidden release file")
            actual[name]=hashlib.sha256(p.read_bytes()).hexdigest()
    if actual!=expected:
        raise ValueError("Release bytes or file set changed")
    return data

if __name__=="__main__":
    try:
        if len(sys.argv)!=4:raise ValueError("Expected directory, target, commit")
        report=verify(*sys.argv[1:])
        print("M25_RELEASE_INTEGRITY_PASS",report["target"],report["commit"])
    except (ValueError,OSError,TypeError):
        raise SystemExit("Release verification failed; no promotion allowed.")
