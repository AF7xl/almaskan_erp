"""Check a standalone demo web build before any public hosting.

Static packaging checks only; browser network/UX acceptance and ownership
approval are separate. Never publish a live ERP build as a public demo.
"""
from pathlib import Path
import sys

def verify(root):
    root=Path(root)
    script=root/"main.dart.js"
    if not script.is_file() or not (root/"index.html").is_file():
        raise SystemExit("Missing compiled demo")
    markers=(b"DEMONSTRATION ONLY",b"Fictional data")
    bundle=script.read_bytes()
    if not all(m in bundle for m in markers):
        raise SystemExit("Missing fictional-data banner")
    forbidden=(b"njzotqunubczpvhzmysb",b"sb_publishable_",b"sb_secret_",b"service_role",
               b"/auth/v1/token",b"/rest/v1/erp_company")
    for f in root.rglob("*"):
        if f.is_file() and f.suffix.lower() in {".js",".json",".html",".map",".wasm",".txt",".yaml",".env"}:
            data=f.read_bytes()
            if any(marker in data for marker in forbidden):
                raise SystemExit("Live configuration or backend marker detected in demo build")
    print("PUBLIC_DEMO_STATIC_ISOLATION_PASS")

if __name__=="__main__":
    if len(sys.argv)!=2:
        raise SystemExit("Usage: check_public_demo.py BUILD_DIR")
    verify(sys.argv[1])
