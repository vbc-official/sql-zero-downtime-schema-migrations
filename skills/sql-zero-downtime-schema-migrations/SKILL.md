---
name: sql-zero-downtime-schema-migrations
description: >-
  Use when: Renaming, splitting, or changing data types of columns on high-traffic production tables. Plans and executes backward-compatible expand-and-contract schema migrations that avoid table-locking DDL and protect rolling application deployments. Produces: Multi-phase migration plan (Expand, Backfill, Validate, Switch, Contract) with rollback path at each gate. | Kích hoạt khi cần: Di chuyển Schema Cơ sở Dữ liệu Không Downtime với Expand-and-Contract - Lập kế hoạch và thực thi migration schema theo mô hình expand-and-contract tương thích ngược, tránh khóa bảng DDL và bảo vệ quá trình rolling deployment..
---

# Zero-Downtime Expand-and-Contract Database Schema Migrations (Di chuyển Schema Cơ sở Dữ liệu Không Downtime với Expand-and-Contract)

> **Language Rule / Quy tắc ngôn ngữ:** Respond in the user's language (English or Vietnamese) or bilingually when requested.
> **Category / Danh mục:** Database & SQL Engineering | **Repository:** `vbc-official/sql-zero-downtime-schema-migrations`
> **VI Summary:** Lập kế hoạch và thực thi migration schema theo mô hình expand-and-contract tương thích ngược, tránh khóa bảng DDL và bảo vệ quá trình rolling deployment.

## 1. When to Use / Khi nào kích hoạt
- Renaming, splitting, or changing data types of columns on high-traffic production tables.
- Adding NOT NULL constraints, foreign keys, or unique indexes without blocking concurrent reads and writes.
- Coordinating database changes across blue-green or rolling Kubernetes deployments where old and new code run simultaneously.

## 2. Core Principles & Standards / Nguyên tắc & Tiêu chuẩn
- Never run long-holding ACCESS EXCLUSIVE lock DDL without lock_timeout and statement_timeout guards.
- Separate schema evolution into Expand (backward-compatible additions), Backfill (batched), Switch (dual-read/write), and Contract (cleanup) phases.
- Use PostgreSQL NOT VALID + VALIDATE CONSTRAINT for CHECK and FOREIGN KEY constraints so validation runs under SHARE UPDATE EXCLUSIVE without blocking writes.

## 3. Required Inputs / Dữ liệu đầu vào
| Input Field | Requirement & Format |
| :--- | :--- |
| **Target Schema Change** | Current DDL and desired final DDL (column add/drop/rename/type change). |
| **Table Size & Write Rate** | Row count, disk size, and peak TPS/QPS on the target table. |
| **Deployment Model** | Rolling deploy window, N-1 code compatibility duration, and migration runner. |
| **RDBMS Version** | PostgreSQL (e.g., 14/15/16) or MySQL 8.0 (INSTANT/INPLACE algorithm support). |

## 4. Step-by-Step Workflow / Quy trình thực hiện
### Step 1: Set Lock and Statement Timeouts
  - Prepend SET lock_timeout = '2s'; SET statement_timeout = '30s'; to every migration session so blocked DDL fails fast instead of queuing all app traffic behind it.
  - Configure retry-with-backoff in the migration runner if lock_timeout triggers.

### Step 2: Execute the Expand Phase
  - Add new nullable columns or shadow tables (in PostgreSQL 11+, ADD COLUMN ... DEFAULT constant is metadata-only unless volatile).
  - Attach a dual-write trigger or application-level dual-write so new writes populate both old and new columns.

### Step 3: Run Throttled Batched Backfill
  - Backfill historical rows in keyset-paginated batches (e.g., 1,000-5,000 rows per transaction) with short sleeps or replication-lag checks between batches.
  - Trigger periodic VACUUM (or rely on tuned autovacuum) during large backfills to prevent dead-tuple bloat.

### Step 4: Add Constraints Without Full Locks
  - Build unique indexes with CREATE UNIQUE INDEX CONCURRENTLY, then attach via ALTER TABLE ... ADD CONSTRAINT ... USING INDEX.
  - Add NOT NULL or CHECK constraints as CHECK (col IS NOT NULL) NOT VALID, followed by VALIDATE CONSTRAINT in a separate transaction.

### Step 5: Switch Reads and Execute Contract Phase
  - Deploy application code reading from the new column/table, verify metrics, and stop dual-writing to the legacy column.
  - After the rollback window closes, drop the legacy trigger and column in a final cleanup migration.

## 5. Rules, Formulas & Guardrails / Quy tắc kiểm soát
- Lock Queue Rule: Even a fast ALTER TABLE needing ACCESS EXCLUSIVE will block all subsequent SELECTs if an earlier long-running query holds ACCESS SHARE.
- Safe Batch Size: Keep backfill transactions under 100-300 ms and < 5,000 rows to bound WAL generation and replica lag.
- Constraint Rule: Always use NOT VALID followed by VALIDATE CONSTRAINT for CHECK and FOREIGN KEY on tables > 10,000 rows.

## 6. Common Pitfalls & Verification Checklist / Lỗi thường gặp & Checklist nghiệm thu
### Common Pitfalls to Avoid
- [!] Running ALTER TABLE ... ALTER COLUMN TYPE directly on a 100M-row table, triggering a full table rewrite under ACCESS EXCLUSIVE lock.
- [!] Using ALTER TABLE ... RENAME COLUMN while N-1 application pods are still querying the old column name.
- [!] Running an unbounded single UPDATE table SET new_col = old_col across millions of rows, causing massive WAL spikes, replication lag, and bloat.

### Verification Checklist
- [ ] Multi-phase migration plan (Expand, Backfill, Validate, Switch, Contract) with rollback path at each gate.
- [ ] Lock-timeout-guarded DDL scripts using CONCURRENTLY and NOT VALID patterns.
- [ ] Idempotent, keyset-paginated backfill script with lag/throttling controls.
- [ ] Post-switch verification checklist before dropping legacy columns.
