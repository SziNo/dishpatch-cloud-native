#!/usr/bin/env python3
"""Checks that the copies in k8s/apps/dishpatch are what their sources say (app-lint, every pull request).

Kustomize reads files only inside k8s/apps/dishpatch, and a PrometheusRule cannot point to a rule file, so a few
things live there twice. Each copy has one source, in the app:

  k8s/apps/dishpatch/setup/setup.sql              == apps/dishpatch/db/setup.sql
  k8s/apps/dishpatch/prometheusrule-app.yaml      spec.groups == apps/dishpatch/alerts/rules.yaml
  k8s/apps/dishpatch/prometheusrule-slo.yaml      spec.groups == apps/dishpatch/alerts/slo-rules.yaml (Sloth's)
  the postgres image of every psql Job            == the one in apps/dishpatch/compose.yaml

The rule files are wrapped as text, not parsed: the copy keeps the source's lines exactly, indented under spec.

    python3 -I .github/scripts/check-dishpatch-k8s.py           # check (CI)
    python3 -I .github/scripts/check-dishpatch-k8s.py --write   # write the copies again from their sources
"""
import re
import sys
from pathlib import Path

APP = Path("apps/dishpatch")
K8S = Path("k8s/apps/dishpatch")

RULES = {
    "prometheusrule-app.yaml": (
        APP / "alerts/rules.yaml",
        "dishpatch-app",
        "The app's own alerts (apps/dishpatch/alerts/rules.yaml): symptoms only, nothing about the faults.",
    ),
    "prometheusrule-slo.yaml": (
        APP / "alerts/slo-rules.yaml",
        "dishpatch-slo",
        "The SLOs' recording rules, made by Sloth from apps/dishpatch/catalog/slos.yaml (no alerts in them).",
    ),
}


def wrap(source: Path, name: str, what: str) -> str:
    """A PrometheusRule whose spec is the source file from its `groups:` line on, indented by two spaces."""
    lines = source.read_text(encoding="utf-8").splitlines()
    start = next(i for i, line in enumerate(lines) if line.startswith("groups:"))
    body = "\n".join(("  " + line) if line else "" for line in lines[start:])
    return (
        f"# {what}\n"
        f"# GENERATED from {source} by .github/scripts/check-dishpatch-k8s.py --write: do not edit here, edit the source.\n"
        "# The platform's Prometheus loads every PrometheusRule of every namespace.\n"
        "apiVersion: monitoring.coreos.com/v1\n"
        "kind: PrometheusRule\n"
        "metadata:\n"
        f"  name: {name}\n"
        "spec:\n"
        f"{body}\n"
    )


def postgres_image(text: str) -> str | None:
    match = re.search(r"image:\s*(postgres:\S+)", text)
    return match.group(1) if match else None


def main() -> int:
    write = "--write" in sys.argv[1:]
    problems = []

    sql_source, sql_copy = APP / "db/setup.sql", K8S / "setup/setup.sql"
    if write:
        sql_copy.write_text(sql_source.read_text(encoding="utf-8"), encoding="utf-8")
    elif sql_copy.read_text(encoding="utf-8") != sql_source.read_text(encoding="utf-8"):
        problems.append(f"{sql_copy} differs from {sql_source}")

    for file, (source, name, what) in RULES.items():
        expected = wrap(source, name, what)
        target = K8S / file
        if write:
            target.write_text(expected, encoding="utf-8")
        elif not target.exists() or target.read_text(encoding="utf-8") != expected:
            problems.append(f"{target} is not {source} wrapped (run with --write)")

    compose = postgres_image((APP / "compose.yaml").read_text(encoding="utf-8"))
    for job_file in (K8S / "setup-job.yaml", Path("k8s/jobs/link-demo-users/job.yaml")):
        job = postgres_image(job_file.read_text(encoding="utf-8"))
        if compose != job:
            problems.append(f"{job_file} runs {job}, compose.yaml {compose}: move them together")

    for problem in problems:
        print(problem)
    print(f"k8s/apps/dishpatch copies: {'written' if write else f'{len(problems)} problem(s)'}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
