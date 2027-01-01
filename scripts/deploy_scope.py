#!/usr/bin/env python3
"""Work out which services a release changes.

The baseline is the last published release, which is what the box is meant to
be running. The paths that changed between it and the release being deployed
decide the scope:

    base role, shared configuration, the deploy workflow itself  -> everything
    one service's role or playbook                               -> that service
    a moved image digest                                         -> the service that runs it
    docs, tests, other workflows                                 -> nothing
    anything the rules do not cover                              -> everything

It is safer to over-deploy than to miss a change, and every role is idempotent.
With no published release there is nothing to compare with, so everything runs.

    deploy_scope.py --tag 1.4.0
    deploy_scope.py --tag 1.4.0 --target seafile      a manual run of one service

Writes the scope to $GITHUB_OUTPUT and a short report to $GITHUB_STEP_SUMMARY
when they are set, and prints the report either way.
"""

import argparse
import fnmatch
import json
import os
import re
import subprocess
import sys

# The box's order: each service waits for the one before.
SERVICES = ["base", "traefik", "website", "seafile"]

VERSIONS = "group_vars/all/versions.yml"

# Which service runs each image in versions.yml.
IMAGES = {
    "traefik": "traefik",
    "website": "website",
    "seafile": "seafile",
    "mariadb": "seafile",
    "memcached": "seafile",
}

# The first matching rule wins. A rule maps to a list of services, or "all".
RULES = [
    # The deploy itself: a changed deploy is proven by running it.
    (".github/workflows/release.yml", "all"),
    (".github/actions/*", "all"),
    # Everything else that only builds, tests or documents the repo.
    (".github/*", []),
    ("tests/*", []),
    ("*.md", []),
    ("LICENSE", []),
    (".gitignore", []),
    (".yamllint", []),
    ("release-please-config.json", []),
    (".release-please-manifest.json", []),
    # The image versions: decided by which key moved, see versions_scope().
    (VERSIONS, "versions"),
    # One service: its role, its playbook.
    ("roles/traefik/*", ["traefik"]),
    ("playbooks/traefik.yml", ["traefik"]),
    ("roles/website/*", ["website"]),
    ("playbooks/website.yml", ["website"]),
    ("roles/seafile/*", ["seafile"]),
    ("playbooks/seafile.yml", ["seafile"]),
    # Shared by every service.
    ("roles/base/*", "all"),
    ("playbooks/base.yml", "all"),
    ("group_vars/*", "all"),
    ("inventory.yml", "all"),
    ("ansible.cfg", "all"),
    ("requirements.yml", "all"),
    ("site.yml", "all"),
]


def parse_versions(text):
    """The `key: value` lines of versions.yml."""
    found = {}
    for line in text.splitlines():
        match = re.match(r"^([A-Za-z0-9_]+):\s*(\S.*?)\s*$", line)
        if match:
            found[match.group(1)] = match.group(2)
    return found


def versions_scope(old_text, new_text):
    """Which services a change to versions.yml touches, by the keys that moved."""
    if old_text is None:
        return "all", "versions.yml did not exist in the baseline"
    old, new = parse_versions(old_text), parse_versions(new_text)
    moved = sorted(key for key in set(old) | set(new) if old.get(key) != new.get(key))
    services = set()
    for key in moved:
        service = IMAGES.get(key.split("_image")[0])
        if service:
            services.add(service)
        else:
            return "all", f"{key} in versions.yml is not tied to one service"
    return sorted(services, key=SERVICES.index), ", ".join(moved) or "no key changed"


def classify(path):
    """The rule that covers a path: its services, or "all", or "versions"."""
    for pattern, scope in RULES:
        if fnmatch.fnmatchcase(path, pattern):
            return scope, pattern
    return "all", "no rule covers it"


def compute_scope(paths, old_versions=None, new_versions=None):
    """The services to deploy and why, for a list of changed paths."""
    services = set()
    reasons = []
    for path in sorted(paths):
        scope, rule = classify(path)
        detail = rule if rule == "no rule covers it" else f"matches {rule}"
        if scope == "versions":
            scope, detail = versions_scope(old_versions, new_versions)
        if scope == "all":
            services.update(SERVICES)
            reasons.append((path, "everything", detail))
        elif scope:
            services.update(scope)
            reasons.append((path, ", ".join(scope), detail))
        else:
            reasons.append((path, "nothing", detail))
    return [s for s in SERVICES if s in services], reasons


def git(*args):
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout


def git_show(ref, path):
    result = subprocess.run(["git", "show", f"{ref}:{path}"], capture_output=True, text=True)
    return result.stdout if result.returncode == 0 else None


def latest_published_release():
    """The newest release that is not a draft, or None."""
    out = subprocess.run(
        ["gh", "release", "list", "--exclude-drafts", "--limit", "1", "--json", "tagName", "--jq", ".[0].tagName"],
        capture_output=True,
        text=True,
    )
    tag = out.stdout.strip()
    return tag if out.returncode == 0 and tag else None


def report(tag, baseline, services, reasons, note):
    lines = [f"### What release {tag} deploys", ""]
    lines.append(f"- **Baseline:** {baseline or 'none, there is no published release yet'}")
    lines.append(f"- **Services:** {', '.join(services) if services else 'none'}")
    if note:
        lines.append(f"- **Why:** {note}")
    if reasons:
        lines += ["", "Changed paths and the rule behind each:", ""]
        lines += [f"- `{path}`: {where} ({detail})" for path, where, detail in reasons[:60]]
        if len(reasons) > 60:
            lines.append(f"- and {len(reasons) - 60} more")
    return "\n".join(lines) + "\n"


def write_output(values):
    path = os.environ.get("GITHUB_OUTPUT")
    if not path:
        return
    with open(path, "a", encoding="utf-8") as out:
        for key, value in values.items():
            out.write(f"{key}={value}\n")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--tag", required=True, help="the release tag being deployed")
    parser.add_argument("--target", default="", help="a manual run: all or one service")
    parser.add_argument("--baseline", help="compare with this tag instead of the latest published release")
    args = parser.parse_args(argv)

    baseline = args.baseline or latest_published_release()
    reasons, note = [], ""

    if args.target:
        if args.target != "all" and args.target not in SERVICES:
            print(f"::error::unknown target {args.target}", file=sys.stderr)
            return 1
        services = SERVICES if args.target == "all" else [args.target]
        note = f"a manual run with target {args.target}, so the changes since the baseline do not matter"
    elif baseline is None:
        services = SERVICES
        note = "there is no published release to compare with, so everything runs"
    elif baseline == args.tag:
        services = []
        note = "this release is already the baseline, so there is nothing new"
    else:
        paths = git("diff", "--name-only", baseline, args.tag).split("\n")
        paths = [p for p in paths if p]
        old = git_show(baseline, VERSIONS)
        new = git_show(args.tag, VERSIONS)
        services, reasons = compute_scope(paths, old, new)
        if not paths:
            note = "no file changed since the baseline"

    text = report(args.tag, baseline, services, reasons, note)
    print(text)
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as out:
            out.write(text)

    outputs = {
        "baseline": baseline or "",
        "any": "true" if services else "false",
        "services": ",".join(services),
        # One line of JSON for the report: which path put which service in scope.
        "reasons": json.dumps([{"path": p, "services": s, "rule": d} for p, s, d in reasons[:60]]),
    }
    for service in SERVICES:
        outputs[service] = "true" if service in services else "false"
    write_output(outputs)
    return 0


if __name__ == "__main__":
    sys.exit(main())
