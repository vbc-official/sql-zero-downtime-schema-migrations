import fs from "node:fs";
import path from "node:path";

export interface SkillInputSpec {
  field: string;
  detail: string;
}

export interface WorkflowStepSpec {
  stepTitle: string;
  actions: string[];
}

export interface SkillSpecification {
  id: string;
  slug: string;
  title: string;
  description: string;
  category: string;
  language: string;
  inputsRequired: SkillInputSpec[];
  workflowSteps: WorkflowStepSpec[];
  rules: string[];
  pitfalls: string[];
  checklist: string[];
}

export interface ValidationSummary {
  slug: string;
  ready: boolean;
  readinessPercent: number;
  presentFields: string[];
  missingFields: string[];
}

export const SKILL_SPEC: SkillSpecification = {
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
};

export function createInputTemplate(): Record<string, string> {
  const template: Record<string, string> = {};
  for (const item of SKILL_SPEC.inputsRequired) {
    template[item.field] = "";
  }
  return template;
}

export function validateSkillInput(payload: Record<string, unknown>): ValidationSummary {
  const presentFields: string[] = [];
  const missingFields: string[] = [];
  for (const item of SKILL_SPEC.inputsRequired) {
    const raw = payload[item.field];
    const hasValue = raw !== undefined && raw !== null && String(raw).trim().length > 0;
    if (hasValue) presentFields.push(item.field);
    else missingFields.push(item.field);
  }
  const total = SKILL_SPEC.inputsRequired.length;
  const readinessPercent = total > 0 ? Math.round((presentFields.length / total) * 1000) / 10 : 100;
  return { slug: SKILL_SPEC.slug, ready: missingFields.length === 0, readinessPercent, presentFields, missingFields };
}

function runCli(): void {
  const args = process.argv.slice(2);
  if (args.includes("--checklist")) {
    console.log(SKILL_SPEC.checklist.map((item, idx) => `${idx + 1}. [ ] ${item}`).join("\n"));
    return;
  }
  const tplIdx = args.indexOf("--template");
  if (tplIdx !== -1 && args[tplIdx + 1]) {
    const outPath = path.resolve(args[tplIdx + 1]);
    fs.writeFileSync(outPath, JSON.stringify(createInputTemplate(), null, 2) + "\n", "utf8");
    console.log("Wrote template:", outPath);
    return;
  }
  const valIdx = args.indexOf("--validate");
  if (valIdx !== -1 && args[valIdx + 1]) {
    const parsed = JSON.parse(fs.readFileSync(path.resolve(args[valIdx + 1]), "utf8")) as Record<string, unknown>;
    const result = validateSkillInput(parsed);
    console.log(JSON.stringify(result, null, 2));
    if (!result.ready) process.exitCode = 2;
    return;
  }
  console.log(JSON.stringify({
    id: SKILL_SPEC.id,
    slug: SKILL_SPEC.slug,
    title: SKILL_SPEC.title,
    category: SKILL_SPEC.category,
    inputs: SKILL_SPEC.inputsRequired.map((x) => x.field),
  }, null, 2));
}

if (process.argv[1] && process.argv[1].endsWith("skill_runner.ts")) {
  runCli();
}
