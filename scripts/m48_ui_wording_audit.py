"""Heuristic review candidates, not confirmed UX defects."""
import json
from pathlib import Path
import re
pattern=re.compile(r"\b(?:RPC|SQLSTATE|OAuth|JSON|HTTP [45]\d\d|stack trace|PostgREST|Supabase|webhook|isolate|provider acknowledgment|XML reconciliation|callback|UUID|idempotency)\b",re.I)
rows=[]
for path in sorted(Path("lib").rglob("*.dart")):
    if any(x in path.name for x in ("lab","incident_monitor","runtime_diagnostics","maintenance","founder","operator")):
        continue
    for n,line in enumerate(path.read_text().splitlines(),1):
        # Focus on UI literals; interpolations still require human review.
        for match in re.finditer(r"(?:Text|TextSpan|InputDecoration)\s*\(\s*(?:text\s*:\s*|labelText\s*:\s*)?(['\"])(.*?)\1",line):
            value=match.group(2)
            if pattern.search(value):
                rows.append({"file":str(path),"line":n,"candidate":value[:180]})
Path("qa-wording.json").write_text(json.dumps({"status":"manual-review-needed","candidates":rows},indent=2)+"\n")
print(f"Customer wording audit: {len(rows)} candidates (not confirmed defects)")
