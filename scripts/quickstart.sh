#!/usr/bin/env bash
set -euo pipefail

SKILL_ID="054"
SKILL_SLUG="sql-zero-downtime-schema-migrations"
REPO_URL="https://github.com/vbc-official/sql-zero-downtime-schema-migrations.git"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

show_help() {
  cat <<EOF
Usage: bash scripts/quickstart.sh [--info | --inputs | --checklist | --template FILE | --validate FILE | --install DIR]
Skill: [${SKILL_ID}] ${SKILL_SLUG}
EOF
}

show_info() {
  printf 'Skill ID: %s\n' "${SKILL_ID}"
  printf 'Slug:     %s\n' "${SKILL_SLUG}"
  printf 'Repo:     %s\n' "${REPO_URL}"
}

show_inputs() {
  printf 'Required inputs for %s:\n' "${SKILL_SLUG}"
  printf '  - %s: %s\n' "Target Schema Change" "Current DDL and desired final DDL (column add/drop/rename/type change)."
  printf '  - %s: %s\n' "Table Size & Write Rate" "Row count, disk size, and peak TPS/QPS on the target table."
  printf '  - %s: %s\n' "Deployment Model" "Rolling deploy window, N-1 code compatibility duration, and migration runner."
  printf '  - %s: %s\n' "RDBMS Version" "PostgreSQL (e.g., 14/15/16) or MySQL 8.0 (INSTANT/INPLACE algorithm support)."
}

show_checklist() {
  printf 'Verification checklist for %s:\n' "${SKILL_SLUG}"
  printf '%s\n' "1. [ ] Multi-phase migration plan (Expand, Backfill, Validate, Switch, Contract) with rollback path at each gate."
  printf '%s\n' "2. [ ] Lock-timeout-guarded DDL scripts using CONCURRENTLY and NOT VALID patterns."
  printf '%s\n' "3. [ ] Idempotent, keyset-paginated backfill script with lag/throttling controls."
  printf '%s\n' "4. [ ] Post-switch verification checklist before dropping legacy columns."
}

MODE="${1:---info}"
case "${MODE}" in
  --help|-h) show_help ;;
  --info) show_info ;;
  --inputs) show_inputs ;;
  --checklist) show_checklist ;;
  --playbook)
    printf 'Workflow Playbook for %s:\n' "${SKILL_SLUG}"
  printf '%s\n' "1. Set Lock and Statement Timeouts"
  printf '   - %s\n' "Prepend SET lock_timeout = '2s'; SET statement_timeout = '30s'; to every migration session so blocked DDL fails fast instead of queuing all app traffic behind it."
  printf '   - %s\n' "Configure retry-with-backoff in the migration runner if lock_timeout triggers."
  printf '%s\n' "2. Execute the Expand Phase"
  printf '   - %s\n' "Add new nullable columns or shadow tables (in PostgreSQL 11+, ADD COLUMN ... DEFAULT constant is metadata-only unless volatile)."
  printf '   - %s\n' "Attach a dual-write trigger or application-level dual-write so new writes populate both old and new columns."
  printf '%s\n' "3. Run Throttled Batched Backfill"
  printf '   - %s\n' "Backfill historical rows in keyset-paginated batches (e.g., 1,000-5,000 rows per transaction) with short sleeps or replication-lag checks between batches."
  printf '   - %s\n' "Trigger periodic VACUUM (or rely on tuned autovacuum) during large backfills to prevent dead-tuple bloat."
  printf '%s\n' "4. Add Constraints Without Full Locks"
  printf '   - %s\n' "Build unique indexes with CREATE UNIQUE INDEX CONCURRENTLY, then attach via ALTER TABLE ... ADD CONSTRAINT ... USING INDEX."
  printf '   - %s\n' "Add NOT NULL or CHECK constraints as CHECK (col IS NOT NULL) NOT VALID, followed by VALIDATE CONSTRAINT in a separate transaction."
  printf '%s\n' "5. Switch Reads and Execute Contract Phase"
  printf '   - %s\n' "Deploy application code reading from the new column/table, verify metrics, and stop dual-writing to the legacy column."
  printf '   - %s\n' "After the rollback window closes, drop the legacy trigger and column in a final cleanup migration."
    printf '\nRules & Guardrails:\n'
  printf '  * %s\n' "Lock Queue Rule: Even a fast ALTER TABLE needing ACCESS EXCLUSIVE will block all subsequent SELECTs if an earlier long-running query holds ACCESS SHARE."
  printf '  * %s\n' "Safe Batch Size: Keep backfill transactions under 100-300 ms and < 5,000 rows to bound WAL generation and replica lag."
  printf '  * %s\n' "Constraint Rule: Always use NOT VALID followed by VALIDATE CONSTRAINT for CHECK and FOREIGN KEY on tables > 10,000 rows."
    ;;
  --template)
    OUT_FILE="${2:-input-template.json}"
    if command -v python >/dev/null 2>&1; then python "${SCRIPT_DIR}/run_skill.py" --template "${OUT_FILE}"; else node "${SCRIPT_DIR}/validate_skill.js" --template "${OUT_FILE}"; fi
    ;;
  --validate)
    IN_FILE="${2:?Missing input JSON file path}"
    if command -v python >/dev/null 2>&1; then python "${SCRIPT_DIR}/run_skill.py" --validate "${IN_FILE}"; else node "${SCRIPT_DIR}/validate_skill.js" --validate "${IN_FILE}"; fi
    ;;
  --install)
    TARGET_DIR="${2:-.agents/skills/${SKILL_SLUG}}"
    git clone "${REPO_URL}" "${TARGET_DIR}"
    ;;
  *)
    show_help
    exit 1
    ;;
esac
