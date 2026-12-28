"""Fail-closed promotion transaction for isolated staging release adapters.

The adapter must provide an exclusive promotion lock and verified identities.
No production adapter or credentials are supplied by this module.
"""
from dataclasses import dataclass
import hashlib
import re

SHA = re.compile(r"[0-9a-f]{40}")
DIGEST = re.compile(r"[0-9a-f]{64}")
CHECKS = {"reproduced", "native", "chrome", "artifact", "regression"}

@dataclass(frozen=True)
class Release:
    revision: str
    digest: str

    def __post_init__(self):
        if not SHA.fullmatch(self.revision) or not DIGEST.fullmatch(self.digest):
            raise ValueError("Invalid release identity")

def require(condition, reason):
    if not condition:
        raise ValueError(reason)

def promote(adapter, baseline, candidate, evidence, approval):
    require(isinstance(baseline, Release) and isinstance(candidate, Release)
            and baseline != candidate, "Distinct verified releases required")
    require(adapter.scope == "isolated_staging", "Production or unknown scope forbidden")
    require(evidence == {"revision":candidate.revision,"digest":candidate.digest,
                         "checks":dict.fromkeys(CHECKS, True)}
            and all(v is True for v in evidence["checks"].values()), "Exact green evidence missing")
    require(approval == {"scope":"isolated_staging","baseline":baseline.revision,
                         "baseline_digest":baseline.digest,"revision":candidate.revision,
                         "digest":candidate.digest,"approved":True}
            and approval["approved"] is True, "Approval missing or stale")
    with adapter.lock():
        require(adapter.current() == baseline and adapter.probe(baseline) is True,
                "Baseline unavailable or changed")
        require(adapter.verify_bundle(candidate) is True, "Candidate artifact changed")
        try:
            adapter.publish(candidate)
            if adapter.current() == candidate and adapter.probe(candidate) is True:
                return "promoted"
        except (OSError, ValueError):
            pass
        # A publish timeout may still have changed the active release. Never
        # retry a write or roll back an unrelated deployment blindly.
        active = adapter.current()
        if active == baseline:
            require(adapter.probe(baseline) is True, "Baseline unhealthy; escalate")
            return "blocked_no_change"
        require(active == candidate, "Unknown active release; intervention required")
        require(adapter.verify_bundle(baseline) is True, "Rollback bytes unavailable")
        adapter.rollback(baseline)
        require(adapter.current() == baseline and adapter.probe(baseline) is True,
                "Rollback not verified; intervene")
        return "rolled_back"
