#!/usr/bin/env python3
"""Checks that the copies in k8s/apps/dishpatch are what their sources say (app-lint, every pull request).

Kustomize reads files only inside k8s/apps/dishpatch, and a PrometheusRule cannot point to a rule file, so a few
things live there twice. Each copy has one source, in the app:

  k8s/apps/dishpatch/setup/setup.sql              == apps/dishpatch/db/setup.sql
  k8s/apps/dishpatch/prometheusrule-app.yaml      spec.groups == apps/dishpatch/alerts/rules.yaml, every alert with the
                                                  label namespace: dishpatch added (phase E: the analyzer needs it)
  k8s/apps/dishpatch/prometheusrule-slo.yaml      spec.groups == apps/dishpatch/alerts/slo-rules.yaml (Sloth's)
  the postgres image of every psql Job            == the one in apps/dishpatch/compose.yaml

Sloth's file is wrapped as text: the copy keeps its lines exactly, indented under spec. The app's alerts are parsed
and written again (PyYAML), because each alert gets one more label: the app's rules aggregate the namespace away
(sum by job), and the analyzer reads the logs and traces of the namespaces an alert names, so without it an alert of
the app would come with no logs at all (docs/project-notes.md, phase E).

    python3 .github/scripts/check-dishpatch-k8s.py           # check (CI); needs PyYAML
    python3 .github/scripts/check-dishpatch-k8s.py --write   # write the copies again from their sources
"""
import copy
import re
import sys
from pathlib import Path

import yaml

APP = Path("apps/dishpatch")
K8S = Path("k8s/apps/dishpatch")

NAMESPACE = "dishpatch"

# Alerts measured in one service about another one it calls get a dependency label naming that one: the analyzer
# counts them for it (the AIOps template's docs/aiops/how-to-use.md). The circuit breaker's state is the api's metric,
# but an open breaker means the payment provider failed (the 2026-12-30 live session: three payment incidents blamed
# on the api).
DEPENDENCIES = {"PaymentCircuitOpen": "dishpatch-payment-provider"}
APP_RULES = (APP / "alerts/rules.yaml", K8S / "prometheusrule-app.yaml")

RULES = {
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


class _Literal(str):
    """A string written as a block (|): the rules' expressions keep their lines."""


yaml.SafeDumper.add_representer(_Literal, lambda dumper, value: dumper.represent_scalar("tag:yaml.org,2002:str", value, style="|"))


def _blocks(value):
    if isinstance(value, dict):
        return {key: _blocks(item) for key, item in value.items()}
    if isinstance(value, list):
        return [_blocks(item) for item in value]
    if isinstance(value, str) and "\n" in value:
        return _Literal(value)
    return value


def app_groups() -> list:
    """The app's rule groups, every alert with namespace: dishpatch, and dependency: where DEPENDENCIES names one (a
    copy: the source's anchors share dicts)."""
    groups = copy.deepcopy(yaml.safe_load(APP_RULES[0].read_text(encoding="utf-8"))["groups"])
    for group in groups:
        for rule in group["rules"]:
            if "alert" in rule:
                rule["labels"] = {**rule.get("labels", {}), "namespace": NAMESPACE}
                if rule["alert"] in DEPENDENCIES:
                    rule["labels"]["dependency"] = DEPENDENCIES[rule["alert"]]
    return groups


def app_rule_file() -> str:
    body = yaml.safe_dump({"groups": _blocks(app_groups())}, sort_keys=False, width=1000, allow_unicode=True)
    return (
        "# The app's own alerts (apps/dishpatch/alerts/rules.yaml): symptoms only, nothing about the faults. Every alert\n"
        "# has one more label than in the source, namespace: dishpatch (the analyzer collects by namespace), and an alert about\n"
        "# a dependency one more, dependency: <its service> (DEPENDENCIES in the script).\n"
        f"# GENERATED from {APP_RULES[0]} by .github/scripts/check-dishpatch-k8s.py --write: do not edit here.\n"
        "apiVersion: monitoring.coreos.com/v1\n"
        "kind: PrometheusRule\n"
        "metadata:\n"
        "  name: dishpatch-app\n"
        "spec:\n" + "".join(("  " + line) if line else line for line in body.splitlines(keepends=True))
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

    if write:
        APP_RULES[1].write_text(app_rule_file(), encoding="utf-8")
    elif yaml.safe_load(APP_RULES[1].read_text(encoding="utf-8"))["spec"]["groups"] != app_groups():
        problems.append(f"{APP_RULES[1]} is not {APP_RULES[0]} with the namespace and dependency labels (run with --write)")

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
