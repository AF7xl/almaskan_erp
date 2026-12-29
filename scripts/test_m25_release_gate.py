import copy
import unittest
from m25_release_gate import verify, ENV, REPO, OWNER_ID, WORKFLOWS

REV = "a" * 40


def fixtures():
    return {
        "ref": {"object": {"sha": REV}},
        "env": {"name": ENV, "protection_rules": [{"type": "required_reviewers",
                 "reviewers": [{"type": "User", "reviewer": {"login": "AF7xl", "id": OWNER_ID}}]}],
                "deployment_branch_policy": {"protected_branches": False, "custom_branch_policies": True}},
        "policy": {"total_count": 1, "branch_policies": [{"name": "main", "type": "branch"}]},
        "ci": {"workflow_runs": [{"head_sha": REV, "head_branch": "main", "event": "push",
                                 "status": "completed", "conclusion": "success"}]},
    }


def fake(data):
    def get(path):
        if path.startswith("/git/ref/"):
            return data["ref"]
        if "deployment-branch-policies" in path:
            return data["policy"]
        if "/environments/" in path:
            return data["env"]
        if "/actions/workflows/" in path:
            return data["ci"]
        raise AssertionError(path)
    return get


class Gate(unittest.TestCase):
    def run_gate(self, data, ref="refs/heads/main", event="workflow_dispatch", repo=REPO, revision=REV):
        return verify(fake(data), revision, ref, event, repo)

    def test_good_fixture(self):
        self.run_gate(fixtures())

    def test_wrong_revision_ref_event_repo(self):
        for kw in [{"revision": "b"*40}, {"revision": "abc"}, {"ref": "refs/heads/lab/seer-repair-exercise"},
                   {"event": "pull_request"}, {"repo": "other/repo"}]:
            with self.subTest(kw=kw), self.assertRaises(ValueError):
                self.run_gate(fixtures(), **kw)

    def test_no_reviewers_or_wrong_owner_or_extra_reviewer(self):
        for config in [[], [{"type": "required_reviewers", "reviewers": [{"type": "User",
                      "reviewer": {"login": "AF7xl", "id": 1}}]}],
                      [{"type": "required_reviewers", "reviewers": [{"type": "User",
                      "reviewer": {"login": "AF7xl", "id": OWNER_ID}}, {"type": "Team"}]}]]:
            d = fixtures()
            d["env"]["protection_rules"] = config
            with self.assertRaises(ValueError):
                self.run_gate(d)

    def test_no_branch_policy_or_extra_branches_or_tag(self):
        for policy in [[], [{"name": "*", "type": "branch"}], [{"name": "main", "type": "tag"}],
                       [{"name": "main", "type": "branch"}, {"name": "dev", "type": "branch"}]]:
            d = fixtures()
            d["policy"] = {"total_count": len(policy), "branch_policies": policy}
            with self.assertRaises(ValueError):
                self.run_gate(d)

    def test_newer_failed_run_blocks_older_success(self):
        d = fixtures()
        earlier = copy.deepcopy(d["ci"]["workflow_runs"][0])
        d["ci"]["workflow_runs"].insert(0, dict(earlier, conclusion="failure"))
        with self.assertRaises(ValueError):
            self.run_gate(d)

    def test_wrong_ci_event_or_missing_or_pending(self):
        for changes in [{"head_sha": "b"*40}, {"head_branch": "feature"}, {"event": "pull_request"},
                        {"status": "in_progress", "conclusion": None}]:
            d = fixtures()
            d["ci"]["workflow_runs"][0].update(changes)
            with self.assertRaises(ValueError):
                self.run_gate(d)
        d = fixtures()
        d["ci"]["workflow_runs"] = []
        with self.assertRaises(ValueError):
            self.run_gate(d)

    def test_customer_signup_acceptance_is_required_on_exact_main_revision(self):
        data = fixtures()
        visited = []
        def get(path):
            if "/actions/workflows/" in path:
                visited.append(path)
                if "m32-customer-acceptance.yml" in path:
                    return {"workflow_runs": []}
            return fake(data)(path)
        with self.assertRaises(ValueError):
            verify(get, REV, "refs/heads/main", "workflow_dispatch", REPO)
        self.assertEqual(len(visited), len(WORKFLOWS))
        self.assertIn("m32-customer-acceptance.yml", visited[-1])
