"""M18 quarantine promotion core. Candidate only: no hosted credentials/network.

The adapter must bind every operation to the same authorized immutable
quarantine object. It must enforce create-only writes, return bounded
streams, and recheck the project and tenant atomically at promotion.
Durable claims, quotas, status UI and an approved private scanner are still
required before a hosted adapter is enabled. Never deletes source evidence.
"""
from dataclasses import dataclass
import hashlib
import re
from uuid import UUID
from m18_file_inspection import inspect, MAX_ATTACHMENT

PATH = re.compile(r"([1-9][0-9]{0,8})/([0-9a-f-]{36})/([0-9a-f-]{36})_([A-Za-z0-9][A-Za-z0-9_. -]{0,150})\.(pdf|png|jpe?g)", re.ASCII | re.IGNORECASE)

@dataclass(frozen=True)
class Result:
    state: str
    digest: str = ""
    size: int = 0

def read_bounded(stream):
    # Reject oversized objects even if the caller's reported length is false.
    with stream:
        data = bytearray()
        while len(data) <= MAX_ATTACHMENT:
            chunk = stream.read(min(65536, MAX_ATTACHMENT + 1 - len(data)))
            if not isinstance(chunk, bytes):
                raise ValueError("nonbinary stream")
            if not chunk:
                return bytes(data)
            data.extend(chunk)
    raise ValueError("oversized stream")

def promote(path, storage, scanner):
    """Return bounded status, never log file names, bytes or scanner messages.

    storage.open_quarantine(path) -> binary stream
    storage.create_approved(path, bytes) -> True for newly created; False
      for existing destination. Must not overwrite, and must validate the
      immutable source identity and project/tenant at commit.
    storage.open_approved(path) -> binary stream
    """
    match = PATH.fullmatch(path) if isinstance(path, str) else None
    if not match:
        return Result("rejected_path")
    try:
        if str(UUID(match[2])) != match[2].lower() or str(UUID(match[3])) != match[3].lower():
            return Result("rejected_path")
        if ".." in match[4]:
            return Result("rejected_path")
    except ValueError:
        return Result("rejected_path")
    try:
        data = read_bounded(storage.open_quarantine(path))
    except ValueError:
        return Result("rejected_size_or_stream")
    except Exception:
        return Result("retry")
    verdict = inspect(data, match[5].lower(), scanner)
    result = lambda state: Result(state, verdict.sha256, verdict.size)
    if verdict.decision != "clean":
        return result(verdict.decision)
    try:
        created = storage.create_approved(path, data)
        if type(created) is not bool:
            return result("retry")
        actual = read_bounded(storage.open_approved(path))
    except Exception:
        return result("retry")
    if actual != data or hashlib.sha256(actual).hexdigest() != verdict.sha256:
        return result("conflict")
    return result("promoted" if created else "already_promoted")
