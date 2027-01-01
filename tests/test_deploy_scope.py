"""Unit tests for scripts/deploy_scope.py: which services a release changes.

    python3 -m unittest discover -s tests -p 'test_*.py'
"""

import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "scripts"))

import deploy_scope  # noqa: E402

OLD_VERSIONS = (
    "website_image: ghcr.io/sushantg2001/website\n"
    "website_image_digest: sha256:" + "a" * 64 + "\n"
)
NEW_VERSIONS = OLD_VERSIONS.replace("a" * 64, "b" * 64)


def scope(*paths, old=OLD_VERSIONS, new=NEW_VERSIONS):
    services, _ = deploy_scope.compute_scope(list(paths), old, new)
    return services


class ClassifyTests(unittest.TestCase):
    def test_a_service_role_changes_only_that_service(self):
        self.assertEqual(scope("roles/seafile/tasks/main.yml"), ["seafile"])
        self.assertEqual(scope("playbooks/traefik.yml"), ["traefik"])
        self.assertEqual(scope("roles/website/templates/docker-compose.yml.j2"), ["website"])

    def test_several_services_come_out_in_the_boxs_order(self):
        self.assertEqual(scope("roles/seafile/a.yml", "roles/traefik/b.yml"), ["traefik", "seafile"])

    def test_shared_configuration_changes_everything(self):
        everything = ["base", "traefik", "website", "seafile"]
        for path in [
            "roles/base/tasks/access.yml",
            "playbooks/base.yml",
            "group_vars/all/vars.yml",
            "inventory.yml",
            "ansible.cfg",
            "requirements.yml",
            "site.yml",
        ]:
            self.assertEqual(scope(path), everything, path)

    def test_the_deploy_itself_changes_everything(self):
        everything = ["base", "traefik", "website", "seafile"]
        self.assertEqual(scope(".github/workflows/release.yml"), everything)
        self.assertEqual(scope(".github/actions/apply-service/action.yml"), everything)

    def test_docs_tests_and_other_workflows_change_nothing(self):
        for path in [
            "README.md",
            "CHANGELOG.md",
            "roles/seafile/README.md",
            "tests/smoke.sh",
            ".github/workflows/ci.yml",
            ".github/PULL_REQUEST_TEMPLATE.md",
            "release-please-config.json",
            ".release-please-manifest.json",
            "LICENSE",
            ".gitignore",
        ]:
            self.assertEqual(scope(path), [], path)

    def test_anything_the_rules_do_not_cover_changes_everything(self):
        self.assertEqual(scope("justfile"), ["base", "traefik", "website", "seafile"])
        self.assertEqual(scope("roles/newservice/tasks/main.yml"), ["base", "traefik", "website", "seafile"])

    def test_a_markdown_file_inside_a_role_changes_nothing(self):
        self.assertEqual(scope("roles/traefik/README.md"), [])


class VersionsTests(unittest.TestCase):
    def test_a_moved_website_digest_changes_only_the_website(self):
        self.assertEqual(scope("group_vars/all/versions.yml"), ["website"])

    def test_an_unchanged_versions_file_changes_nothing(self):
        self.assertEqual(scope("group_vars/all/versions.yml", old=OLD_VERSIONS, new=OLD_VERSIONS), [])

    def test_each_image_belongs_to_the_service_that_runs_it(self):
        for image, service in {"traefik": "traefik", "seafile": "seafile", "mariadb": "seafile", "memcached": "seafile"}.items():
            new = OLD_VERSIONS + f"{image}_image_digest: sha256:{'c' * 64}\n"
            self.assertEqual(scope("group_vars/all/versions.yml", old=OLD_VERSIONS, new=new), [service], image)

    def test_an_unknown_key_changes_everything(self):
        new = NEW_VERSIONS + "something_else: 1\n"
        self.assertEqual(scope("group_vars/all/versions.yml", new=new), ["base", "traefik", "website", "seafile"])

    def test_a_versions_file_missing_from_the_baseline_changes_everything(self):
        self.assertEqual(
            scope("group_vars/all/versions.yml", old=None),
            ["base", "traefik", "website", "seafile"],
        )


class ReasonTests(unittest.TestCase):
    def test_every_path_gets_a_reason(self):
        services, reasons = deploy_scope.compute_scope(["roles/seafile/a.yml", "README.md"], OLD_VERSIONS, NEW_VERSIONS)
        self.assertEqual(services, ["seafile"])
        self.assertEqual([(p, s) for p, s, _ in reasons], [("README.md", "nothing"), ("roles/seafile/a.yml", "seafile")])


if __name__ == "__main__":
    unittest.main()
