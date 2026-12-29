"""Validate only Flutter machine events for the exact trusted regression."""
import json

NAME="independent presentation safety invariants"
FILE="m62_theme_invariants_test.dart"
NAMES={"radius","sidebarWidth","railWidth","pageWidth"}

def confirmed(output, diagnosis):
    if diagnosis not in NAMES or not isinstance(output,str) or len(output)>2_000_000:
        return False
    events=[]
    for line in output.splitlines():
        try: e=json.loads(line)
        except ValueError: continue
        if isinstance(e,dict): events.append(e)
    suites={e["suite"].get("id") for e in events if e.get("type")=="suite"
        and isinstance(e.get("suite"),dict) and str(e["suite"].get("path","")).endswith("/"+FILE)}
    tests={e["test"].get("id") for e in events if e.get("type")=="testStart"
        and isinstance(e.get("test"),dict) and e["test"].get("name")==NAME and e["test"].get("suiteID") in suites}
    failures={e.get("testID") for e in events if e.get("type")=="testDone"
        and e.get("result") in {"error","failure"} and e.get("hidden") is not True}
    marker="M62 "+diagnosis+" invariant"
    return (len(tests)==1 and all(type(i) is int for i in tests) and failures==tests
        and any(e.get("testID") in tests and e.get("type") in {"error","print"}
            and marker in str(e.get("error",e.get("message",""))) for e in events)
        and any(e.get("type")=="done" and e.get("success") is False for e in events))
