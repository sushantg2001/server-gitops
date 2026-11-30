"""Unit tests for scripts/deploy_report.py: what each release's report says, and
that it never holds a secret.

    python3 -m unittest discover -s tests -p 'test_*.py'
"""

import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "scripts"))

import deploy_report  # noqa: E402

FAKE_SECRET = "FAKE-SECRET-VALUE-0123456789"

VERSIONS = {"website_image": "ghcr.io/example/website", "website_image_digest": "sha256:" + "c" * 64}
REASONS = json.dumps([{"path": "roles/website/tasks/main.yml", "services": "website", "rule": "matches roles/website/*"}])


def needs(**overrides):
    base = {
        "scope": {"result": "success", "outputs": {"baseline": "1.3.0", "any": "true", "services": "website,seafile", "reasons": REASONS}},
        "provenance": {"result": "success", "outputs": {}},
        "preview": {"result": "success", "outputs": {"changed": "2"}},
        "approve": {"result": "success", "outputs": {}},
        "base": {"result": "skipped", "outputs": {}},
        "traefik": {"result": "skipped", "outputs": {}},
        "website": {"result": "success", "outputs": {"changed": "1", "smoke": "passed"}},
        "seafile": {"result": "success", "outputs": {"changed": "0", "smoke": "passed"}},
        "publish": {"result": "success", "outputs": {}},
    }
    base.update(overrides)
    return base


def build(n, event="push", jobs=None, approvals=None):
    return deploy_report.build(n, jobs, approvals, VERSIONS, "1.4.0", "https://example.test/run/1", event)


class ReportTests(unittest.TestCase):
    def test_a_good_deploy_says_so_and_names_the_baseline_and_the_image(self):
        report = build(needs())
        self.assertIn("**Result:** deployed. The release is published and is the new baseline.", report)
        self.assertIn("**Baseline:** 1.3.0", report)
        self.assertIn("ghcr.io/example/website@sha256:" + "c" * 64, report)
        self.assertIn("**website:** applied, 1 change(s), smoke checks passed", report)
        self.assertIn("**base:** not applied", report)

    def test_a_failed_smoke_check_names_the_service_and_the_rollback(self):
        n = needs(
            seafile={"result": "failure", "outputs": {"changed": "3", "smoke": "failed"}},
            publish={"result": "skipped", "outputs": {}},
        )
        n["rollback-seafile"] = {"result": "success", "outputs": {}}
        report = build(n)
        self.assertIn("**Result:** failed: seafile. The release stays a draft.", report)
        self.assertIn("**seafile:** failed, its smoke checks failed, went back to 1.3.0", report)
        self.assertIn("**website:** applied", report)

    def test_a_playbook_failure_with_no_baseline_says_there_is_nothing_to_go_back_to(self):
        n = needs(
            scope={"result": "success", "outputs": {"baseline": "", "any": "true", "services": "traefik", "reasons": "[]"}},
            traefik={"result": "failure", "outputs": {"changed": "1"}},
            website={"result": "skipped", "outputs": {}},
            seafile={"result": "skipped", "outputs": {}},
            publish={"result": "skipped", "outputs": {}},
        )
        report = build(n)
        self.assertIn("the playbook failed, there is no published release to go back to", report)
        self.assertIn("**Baseline:** none", report)

    def test_a_rejected_approval_says_nothing_was_applied(self):
        n = needs(approve={"result": "failure", "outputs": {}})
        for name in ("website", "seafile", "publish"):
            n[name] = {"result": "skipped", "outputs": {}}
        self.assertIn("**Result:** not approved, nothing was applied.", build(n))

    def test_a_manual_run_leaves_the_baseline_alone(self):
        n = needs(publish={"result": "skipped", "outputs": {}})
        self.assertIn("applied by hand. The release and the baseline are unchanged.", build(n, event="workflow_dispatch"))

    def test_nothing_in_scope_is_reported_as_such(self):
        n = needs(scope={"result": "success", "outputs": {"baseline": "1.3.0", "any": "false", "services": "", "reasons": "[]"}})
        self.assertIn("nothing to deploy. The release was published.", build(n))

    def test_approver_and_time_come_from_the_api_data(self):
        approvals = [{"state": "approved", "user": {"login": "maintainer"}}]
        jobs = {"jobs": [{"name": "Approve", "started_at": "2026-12-01T10:00:00Z", "completed_at": "2026-12-01T10:05:00Z"}]}
        report = build(needs(), jobs=jobs, approvals=approvals)
        self.assertIn("Approved by maintainer at about 2026-12-01T10:05:00Z.", report)
        self.assertIn("**Started:** 2026-12-01T10:00:00Z, **finished:** 2026-12-01T10:05:00Z", report)


class SecretTests(unittest.TestCase):
    def test_a_secret_in_the_run_context_never_reaches_the_report(self):
        # Only named fields are read. An output that holds a secret, whatever it
        # is called, and one in an unexpected job, must not be copied anywhere.
        n = needs()
        n["website"]["outputs"]["password"] = FAKE_SECRET
        n["seafile"]["outputs"]["SEAFILE_ADMIN_PASSWORD"] = FAKE_SECRET
        n["leaky"] = {"result": "success", "outputs": {"token": FAKE_SECRET}}
        n["scope"]["outputs"]["debug"] = FAKE_SECRET
        os.environ["SEAFILE_ADMIN_PASSWORD"] = FAKE_SECRET
        try:
            report = build(n)
        finally:
            del os.environ["SEAFILE_ADMIN_PASSWORD"]
        self.assertNotIn(FAKE_SECRET, report)
        self.assertNotIn(FAKE_SECRET, deploy_report.summary(report, "deploy-report.md"))

    def test_odd_characters_in_values_cannot_break_out_of_the_markdown(self):
        n = needs(scope={"result": "success", "outputs": {"baseline": "1.3.0`\n# injected", "any": "true", "services": "website", "reasons": "[]"}})
        report = build(n)
        self.assertNotIn("\n# injected", report)


class FilesTests(unittest.TestCase):
    def test_the_command_writes_the_report_and_a_summary_with_an_anchor(self):
        with tempfile.TemporaryDirectory() as tmp:
            paths = {name: os.path.join(tmp, name) for name in ("needs.json", "report.md", "summary.md", "versions.yml")}
            with open(paths["needs.json"], "w", encoding="utf-8") as handle:
                json.dump(needs(), handle)
            with open(paths["versions.yml"], "w", encoding="utf-8") as handle:
                handle.write("website_image: ghcr.io/example/website\nwebsite_image_digest: sha256:" + "d" * 64 + "\n")
            code = deploy_report.main([
                "--needs", paths["needs.json"], "--versions", paths["versions.yml"], "--tag", "1.4.0",
                "--report", paths["report.md"], "--summary", paths["summary.md"],
            ])
            self.assertEqual(code, 0)
            with open(paths["summary.md"], encoding="utf-8") as handle:
                summary = handle.read()
            self.assertTrue(summary.startswith("<!-- deploy-report -->"))
            self.assertTrue(summary.rstrip().endswith("<!-- /deploy-report -->"))
            self.assertIn("deploy-report.md", summary)


if __name__ == "__main__":
    unittest.main()
