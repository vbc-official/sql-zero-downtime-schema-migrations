#!/usr/bin/env python3
"""Python runner and input validator for sql-zero-downtime-schema-migrations."""

import argparse
import json
import sys
from pathlib import Path
from typing import Any, Dict, List

SKILL_SPEC: Dict[str, Any] = json.loads(r"""{
  "id": "054",
  "slug": "sql-zero-downtime-schema-migrations",
  "title": "Zero-Downtime Expand-and-Contract Database Schema Migrations",
  "description": "Plans and executes backward-compatible expand-and-contract schema migrations that avoid table-locking DDL and protect rolling application deployments.",
  "category": "Database & SQL Engineering",
  "language": "en",
  "nd30Compliant": false,
  "inputsRequired": [
    {
      "field": "Target Schema Change",
      "detail": "Current DDL and desired final DDL (column add/drop/rename/type change)."
    },
    {
      "field": "Table Size & Write Rate",
      "detail": "Row count, disk size, and peak TPS/QPS on the target table."
    },
    {
      "field": "Deployment Model",
      "detail": "Rolling deploy window, N-1 code compatibility duration, and migration runner."
    },
    {
      "field": "RDBMS Version",
      "detail": "PostgreSQL (e.g., 14/15/16) or MySQL 8.0 (INSTANT/INPLACE algorithm support)."
    }
  ],
  "workflowSteps": [
    {
      "stepTitle": "Set Lock and Statement Timeouts",
      "actions": [
        "Prepend SET lock_timeout = '2s'; SET statement_timeout = '30s'; to every migration session so blocked DDL fails fast instead of queuing all app traffic behind it.",
        "Configure retry-with-backoff in the migration runner if lock_timeout triggers."
      ]
    },
    {
      "stepTitle": "Execute the Expand Phase",
      "actions": [
        "Add new nullable columns or shadow tables (in PostgreSQL 11+, ADD COLUMN ... DEFAULT constant is metadata-only unless volatile).",
        "Attach a dual-write trigger or application-level dual-write so new writes populate both old and new columns."
      ]
    },
    {
      "stepTitle": "Run Throttled Batched Backfill",
      "actions": [
        "Backfill historical rows in keyset-paginated batches (e.g., 1,000-5,000 rows per transaction) with short sleeps or replication-lag checks between batches.",
        "Trigger periodic VACUUM (or rely on tuned autovacuum) during large backfills to prevent dead-tuple bloat."
      ]
    },
    {
      "stepTitle": "Add Constraints Without Full Locks",
      "actions": [
        "Build unique indexes with CREATE UNIQUE INDEX CONCURRENTLY, then attach via ALTER TABLE ... ADD CONSTRAINT ... USING INDEX.",
        "Add NOT NULL or CHECK constraints as CHECK (col IS NOT NULL) NOT VALID, followed by VALIDATE CONSTRAINT in a separate transaction."
      ]
    },
    {
      "stepTitle": "Switch Reads and Execute Contract Phase",
      "actions": [
        "Deploy application code reading from the new column/table, verify metrics, and stop dual-writing to the legacy column.",
        "After the rollback window closes, drop the legacy trigger and column in a final cleanup migration."
      ]
    }
  ],
  "rules": [
    "Lock Queue Rule: Even a fast ALTER TABLE needing ACCESS EXCLUSIVE will block all subsequent SELECTs if an earlier long-running query holds ACCESS SHARE.",
    "Safe Batch Size: Keep backfill transactions under 100-300 ms and < 5,000 rows to bound WAL generation and replica lag.",
    "Constraint Rule: Always use NOT VALID followed by VALIDATE CONSTRAINT for CHECK and FOREIGN KEY on tables > 10,000 rows."
  ],
  "pitfalls": [
    "Running ALTER TABLE ... ALTER COLUMN TYPE directly on a 100M-row table, triggering a full table rewrite under ACCESS EXCLUSIVE lock.",
    "Using ALTER TABLE ... RENAME COLUMN while N-1 application pods are still querying the old column name.",
    "Running an unbounded single UPDATE table SET new_col = old_col across millions of rows, causing massive WAL spikes, replication lag, and bloat."
  ],
  "checklist": [
    "Multi-phase migration plan (Expand, Backfill, Validate, Switch, Contract) with rollback path at each gate.",
    "Lock-timeout-guarded DDL scripts using CONCURRENTLY and NOT VALID patterns.",
    "Idempotent, keyset-paginated backfill script with lag/throttling controls.",
    "Post-switch verification checklist before dropping legacy columns."
  ]
}""")


def build_template() -> Dict[str, str]:
    """Create starter JSON keyed by every required field."""
    return {item["field"]: "" for item in SKILL_SPEC["inputsRequired"]}


def validate_payload(payload: Dict[str, Any]) -> Dict[str, Any]:
    """Validate input JSON against required fields."""
    missing: List[str] = []
    present: List[str] = []
    for item in SKILL_SPEC["inputsRequired"]:
        field = item["field"]
        val = payload.get(field)
        if val is None or (isinstance(val, str) and not val.strip()):
            missing.append(field)
        else:
            present.append(field)
    total = len(SKILL_SPEC["inputsRequired"])
    score = round((len(present) / total) * 100, 1) if total else 100.0
    return {
        "skill": SKILL_SPEC["slug"],
        "ready": len(missing) == 0,
        "readinessPercent": score,
        "presentFields": present,
        "missingFields": missing,
    }


def render_runbook(payload: Dict[str, Any]) -> str:
    """Render structured Markdown runbook from supplied inputs."""
    lines = [
        f"# Runbook: [{SKILL_SPEC['id']}] {SKILL_SPEC['title']}",
        f"- Category: {SKILL_SPEC['category']}",
        "",
        "## Provided Inputs",
    ]
    for item in SKILL_SPEC["inputsRequired"]:
        field = item["field"]
        lines.append(f"- **{field}**: {payload.get(field, '<missing>')}")
    lines.append("")
    lines.append("## Workflow Steps")
    for idx, step in enumerate(SKILL_SPEC["workflowSteps"], start=1):
        lines.append(f"{idx}. **{step['stepTitle']}**")
        for act in step["actions"]:
            lines.append(f"   - {act}")
    lines.append("")
    lines.append("## Checklist")
    for chk in SKILL_SPEC["checklist"]:
        lines.append(f"- [ ] {chk}")
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description=f"Runner for {SKILL_SPEC['slug']}")
    parser.add_argument("--info", action="store_true")
    parser.add_argument("--checklist", action="store_true")
    parser.add_argument("--template", metavar="FILE")
    parser.add_argument("--validate", metavar="FILE")
    parser.add_argument("--runbook", metavar="FILE")
    args = parser.parse_args()

    if args.template:
        out_path = Path(args.template)
        out_path.write_text(json.dumps(build_template(), indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        print(f"Wrote starter input template to {out_path}")
        return 0
    if args.validate:
        data = json.loads(Path(args.validate).read_text(encoding="utf-8"))
        report = validate_payload(data)
        print(json.dumps(report, indent=2, ensure_ascii=False))
        return 0 if report["ready"] else 2
    if args.runbook:
        data = json.loads(Path(args.runbook).read_text(encoding="utf-8"))
        print(render_runbook(data))
        return 0
    if args.checklist:
        for idx, chk in enumerate(SKILL_SPEC["checklist"], start=1):
            print(f"{idx}. [ ] {chk}")
        return 0

    print(json.dumps({
        "id": SKILL_SPEC["id"],
        "slug": SKILL_SPEC["slug"],
        "title": SKILL_SPEC["title"],
        "category": SKILL_SPEC["category"],
        "requiredInputCount": len(SKILL_SPEC["inputsRequired"]),
        "workflowStepCount": len(SKILL_SPEC["workflowSteps"]),
    }, indent=2, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
