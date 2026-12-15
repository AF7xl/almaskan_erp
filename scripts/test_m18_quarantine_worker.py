"""Synthetic M18 promotion contract tests. No storage or network credentials."""
import io
import unittest
from uuid import uuid4
from m18_file_inspection import MAX_ATTACHMENT
from m18_quarantine_worker import promote
from test_m18_file_inspection import png

class Storage:
    def __init__(self, data):
        self.data = data
        self.approved = None
        self.writes = 0
    def open_quarantine(self, path):
        return io.BytesIO(self.data)
    def create_approved(self, path, data):
        if self.approved is not None:
            return False
        self.writes += 1
        self.approved = data
        return True
    def open_approved(self, path):
        return io.BytesIO(self.approved)

class PromotionTests(unittest.TestCase):
    def setUp(self):
        self.path = f"1/{uuid4()}/{uuid4()}_drawing.png"
        self.storage = Storage(png())
    def promote(self, scanner=lambda data: "clean"):
        return promote(self.path, self.storage, scanner)
    def test_clean_and_retry_idempotency(self):
        first = self.promote()
        second = self.promote()
        self.assertEqual(first.state, "promoted")
        self.assertEqual(second.state, "already_promoted")
        self.assertEqual(first.digest, second.digest)
        self.assertEqual(self.storage.writes, 1)
        self.assertEqual(self.storage.approved, self.storage.data)
    def test_outage_and_infection_never_write(self):
        self.assertEqual(self.promote(lambda _: "unavailable").state, "quarantined")
        self.assertEqual(self.promote(lambda _: "infected").state, "rejected")
        self.assertEqual(self.storage.writes, 0)
    def test_invalid_and_oversized(self):
        self.storage.data = b"not a png"
        self.assertEqual(self.promote().state, "rejected")
        self.storage.data = b"x" * (MAX_ATTACHMENT + 1)
        self.assertEqual(self.promote().state, "rejected_size_or_stream")
        self.assertEqual(self.storage.writes, 0)
    def test_existing_conflict_never_overwrite(self):
        self.storage.approved = b"different"
        self.assertEqual(self.promote().state, "conflict")
        self.assertEqual(self.storage.approved, b"different")
        self.assertEqual(self.storage.writes, 0)
    def test_bad_path(self):
        for path in ("../a.png", self.path + "/a", self.path.replace("drawing", ".."),
                     self.path.replace("1/", "0/", 1), self.path.replace(".png", ".exe")):
            self.assertEqual(promote(path, self.storage, lambda _: "clean").state, "rejected_path")
        self.assertEqual(self.storage.writes, 0)
    def test_interrupted_promotion_retry(self):
        class Interrupted(Storage):
            def create_approved(self, path, data):
                super().create_approved(path, data)
                raise OSError("simulated lost acknowledgement")
        self.storage = Interrupted(png())
        self.assertEqual(self.promote().state, "retry")
        self.storage.create_approved = lambda path, data: False
        self.assertEqual(self.promote().state, "already_promoted")
        self.assertEqual(self.storage.writes, 1)

if __name__ == "__main__":
    unittest.main()
