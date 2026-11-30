#!/usr/bin/env python3
"""Write the deploy report for one run of the release workflow.

The report says what the deploy was for, what it applied and how it went, so a
release can be read afterwards without opening the run. It is published with
the repo, so it must never hold a secret. That is why it reads only named,
non-secret fields: job results, change counts, the scope, the pinned images and
times. Nothing else from the run's context is copied into it.

    deploy_report.py --needs needs.json --jobs jobs.json --approvals approvals.json \\
        --versions group_vars/all/versions.yml --tag 1.4.0 --run-url URL \\
        --event push --report deploy-report.md --summary deploy-summary.md

needs.json is the workflow's `needs` context, jobs.json the run's jobs from the
API and approvals.json the run's approvals. Both of the latter may be missing.
"""

import argparse
import json
import re
import sys

SERVICES = ["base", "traefik", "website", "seafile"]


def load(path):
    if not path:
        return None
    try:
        with open(path, encoding="utf-8") as handle:
            return json.load(handle)
    except (OSError, ValueError):
        return None


def text(value):
    """One short line of plain text: no backticks, no line breaks."""
    return re.sub(r"[`\r\n]+", " ", str(value)).strip()


def pinned_images(versions_path):
    found = {}
    try:
        with open(versions_path, encoding="utf-8") as handle:
            for line in handle:
                match = re.match(r"^([a-z_]+):\s*(\S+)\s*$", line)
                if match:
                    found[match.group(1)] = match.group(2)
    except OSError:
        pass
    return found


def times(jobs):
    started = sorted(j["started_at"] for j in (jobs or {}).get("jobs", []) if j.get("started_at"))
    finished = sorted(j["completed_at"] for j in (jobs or {}).get("jobs", []) if j.get("completed_at"))
    return (started[0] if started else None, finished[-1] if finished else None)


def approval(approvals, jobs):
    who = sorted({a["user"]["login"] for a in (approvals or []) if a.get("state") == "approved" and a.get("user")})
    when = None
    for job in (jobs or {}).get("jobs", []):
        if job.get("name") == "Approve" and job.get("completed_at"):
            when = job["completed_at"]
    return who, when


def service_line(name, needs, baseline):
    job = needs.get(name, {})
    result = job.get("result", "skipped")
    outputs = job.get("outputs", {})
    rollback = needs.get(f"rollback-{name}", {}).get("result", "skipped")
    if result == "skipped":
        return f"- **{name}:** not applied, nothing in scope or an earlier service failed"
    if result == "success":
        changed = text(outputs.get("changed", "?"))
        return f"- **{name}:** applied, {changed} change(s), smoke checks passed"
    if result == "cancelled":
        return f"- **{name}:** cancelled"
    # failure
    smoke = outputs.get("smoke", "")
    where = "its smoke checks failed" if smoke == "failed" else "the playbook failed"
    if rollback == "success":
        outcome = f"went back to {text(baseline)}"
    elif rollback == "failure":
        outcome = f"the rollback to {text(baseline)} failed too, the box needs a look"
    else:
        outcome = "there is no published release to go back to"
    return f"- **{name}:** failed, {where}, {outcome}"


def verdict(needs, event):
    results = {name: job.get("result") for name, job in needs.items()}
    services = [results.get(s) for s in SERVICES]
    if any(r == "failure" for r in services):
        rolled = [s for s in SERVICES if needs.get(s, {}).get("result") == "failure"]
        return f"failed: {', '.join(rolled)}. The release stays a draft."
    if results.get("approve") in ("failure", "cancelled"):
        return "not approved, nothing was applied."
    if results.get("scope") != "success":
        return "stopped before the scope was worked out."
    if results.get("preview") in ("failure", "cancelled") or results.get("provenance") in ("failure", "cancelled"):
        return "stopped before the approval, nothing was applied."
    if needs.get("scope", {}).get("outputs", {}).get("any") != "true":
        return "nothing to deploy." + (" The release was published." if results.get("publish") == "success" else "")
    if event == "workflow_dispatch":
        return "applied by hand. The release and the baseline are unchanged."
    if results.get("publish") == "success":
        return "deployed. The release is published and is the new baseline."
    return "applied, but the release was not published."


def build(needs, jobs, approvals, versions, tag, run_url, event):
    scope = needs.get("scope", {}).get("outputs", {})
    baseline = scope.get("baseline") or ""
    first, last = times(jobs)
    who, when = approval(approvals, jobs)
    out = [f"# Deploy report: {text(tag)}", ""]
    out.append(f"- **Result:** {verdict(needs, event)}")
    out.append(f"- **Release:** {text(tag)}")
    out.append(f"- **Baseline:** {text(baseline) or 'none, there was no published release'}")
    out.append(f"- **Run:** {text(run_url)}")
    if first and last:
        out.append(f"- **Started:** {text(first)}, **finished:** {text(last)}")
    out += ["", "## Scope", ""]
    out.append(f"- **Services:** {text(scope.get('services') or 'none')}")
    try:
        reasons = json.loads(scope.get("reasons") or "[]")
    except ValueError:
        reasons = []
    for item in reasons[:40]:
        out.append(f"- `{text(item.get('path'))}`: {text(item.get('services'))} ({text(item.get('rule'))})")
    out += ["", "## Images", ""]
    image, digest = versions.get("website_image"), versions.get("website_image_digest")
    out.append(f"- **website:** {text(image)}@{text(digest)}" if image and digest else "- **website:** not read")
    out += ["", "## Preview and approval", ""]
    preview = needs.get("preview", {})
    if preview.get("result") == "success":
        out.append(f"- The preview would change {text(preview.get('outputs', {}).get('changed', '?'))} managed file(s). It cannot see packages, users, the firewall rules or the files rendered from secrets.")
    else:
        out.append(f"- The preview {text(preview.get('result', 'did not run'))}.")
    if who:
        out.append(f"- Approved by {', '.join(who)}" + (f" at about {text(when)}." if when else "."))
    else:
        out.append("- No approval was recorded.")
    out += ["", "## Services", ""]
    out += [service_line(s, needs, baseline) for s in SERVICES]
    out.append("")
    return "\n".join(out)


def summary(report_text, asset):
    """A few lines for the release body: the result, then where the full report is."""
    result = next((line for line in report_text.splitlines() if line.startswith("- **Result:**")), "")
    services = [line for line in report_text.splitlines() if line.startswith("- **") and ("applied," in line or "failed," in line)]
    lines = ["<!-- deploy-report -->", "## Deploy", "", result, *services, "", f"The full report is attached as `{asset}`.", "<!-- /deploy-report -->"]
    return "\n".join(lines) + "\n"


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--needs", required=True)
    parser.add_argument("--jobs")
    parser.add_argument("--approvals")
    parser.add_argument("--versions", default="group_vars/all/versions.yml")
    parser.add_argument("--tag", required=True)
    parser.add_argument("--run-url", default="")
    parser.add_argument("--event", default="push")
    parser.add_argument("--report", required=True)
    parser.add_argument("--summary", required=True)
    parser.add_argument("--asset", default="deploy-report.md")
    args = parser.parse_args(argv)

    needs = load(args.needs)
    if not isinstance(needs, dict):
        print("::error::needs.json is not readable", file=sys.stderr)
        return 1
    report_text = build(needs, load(args.jobs), load(args.approvals), pinned_images(args.versions), args.tag, args.run_url, args.event)
    with open(args.report, "w", encoding="utf-8") as handle:
        handle.write(report_text)
    with open(args.summary, "w", encoding="utf-8") as handle:
        handle.write(summary(report_text, args.asset))
    return 0


if __name__ == "__main__":
    sys.exit(main())
