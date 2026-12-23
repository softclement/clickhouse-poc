# ClickHouse Fast PoC: rootless Podman on WSL

## Index

1. [Why ClickHouse is fast](#1-why-clickhouse-is-fast)
2. [Setup](#2-setup)
3. [Schema and engines](#3-schema-and-engines)
4. [CRUD and mutations](#4-crud-and-mutations)
5. [Upsert the ClickHouse way](#5-upsert-the-clickhouse-way)
6. [Parquet ingestion and compression](#6-parquet-ingestion-and-compression)
7. [Real-time rollup](#7-real-time-rollup)
8. [Query performance and profiling](#8-query-performance-and-profiling)
9. [Tuning: fix the slow filter](#9-tuning-fix-the-slow-filter)
10. [Troubleshooting](#10-troubleshooting)
11. [Cheat sheet](#11-cheat-sheet)
12. [Clean the environment](#12-clean-the-environment)

---

## 1. Why ClickHouse is fast

| Feature | What it does | Why it helps reads |
|---|---|---|
| Columnar storage | Each column is stored separately | A query reads only the columns it names |
| Compression | Similar values sit together (LZ4, ZSTD, Delta) | Less disk I/O |
| Vectorized SIMD | Processes blocks of values, not one row at a time | More work per CPU cycle |
| Sparse primary index | One index mark per granule (8192 rows by default) | Small index in memory, skips whole granules |

```mermaid
%%{init: {'theme':'neutral','themeVariables':{'fontSize':'20px'}}}%%
flowchart TD
    A[Query] --> B[Prune partitions]
    B --> C[Sparse index picks granules]
    C --> D[Read only needed columns]
    D --> E[Decompress blocks]
    E --> F[Vectorized aggregation]
```

- **Trade-off:** great at scans and aggregates, weak at frequent single-row updates.
- **Primary key is not unique:** it only controls sorting and skipping.

### What was tested

- **Confirmed:** sections 2 to 9 ran in rootless Podman on WSL2 (WSL 3.0.5.0), server **26.8.73**, with **20,016,305** real NYC Taxi rows.
- **Not yet run:** the local-file fallback and the clean-up commands.
- **Your numbers will vary** with CPU, RAM, disk and network. Tag `26.8` also moves to newer patch releases.

---

## 2. Setup

You need WSL2 Ubuntu, about 4 GB free RAM and a few GB of disk. Run everything from the `clickhouse-poc` folder.

Install Podman:

```bash
sudo apt-get update && sudo apt-get install -y podman unzip
```

Confirm rootless mode (expect `true`):

```bash
podman info --format '{{.Host.Security.Rootless}}'
```

Start ClickHouse (lab-only password):

```bash
podman run -d --name ch \
  -p 127.0.0.1:8123:8123 -p 127.0.0.1:9000:9000 \
  -e CLICKHOUSE_USER=lab -e CLICKHOUSE_PASSWORD=lab123 \
  --ulimit nofile=65536:65536 \
  -v chdata:/var/lib/clickhouse \
  docker.io/clickhouse/clickhouse-server:26.8
```

This warning on `podman run` did not stop the lab: `WARN[0000] "/" is not a shared mount`.

Check it is up (expect `Ok.`; if it fails, wait a few seconds and retry):

```bash
curl http://127.0.0.1:8123/ping
```

Open the CLI (type `exit` to leave):

```bash
bash scripts/ch.sh
```

---

## 3. Schema and engines

In script output, the number under each statement is its run time in seconds.

```bash
bash scripts/ch.sh sql/01_schema.sql
```

| Choice | Reason |
|---|---|
| `ORDER BY (PULocationID, pickup_datetime)` | Filter column first (lower cardinality), then time |
| `PARTITION BY toYYYYMM(...)` | Cheap month-level pruning and `DROP PARTITION` |
| `CODEC(Delta, ZSTD(1))` | Suits timestamps |
| `ReplacingMergeTree(version, is_deleted)` | Latest version per `order_id` wins |

- Keep partitions coarse. Partitioning by day or by ID creates too many parts.

---

## 4. CRUD and mutations

```bash
bash scripts/ch.sh sql/02_crud_mutations.sql
```

Expected: order 1 becomes `PAID`, order 2 disappears, final count is `999998`.

| Operation | What happens | Use it for |
|---|---|---|
| `INSERT` | Writes a new immutable part | Always, in large batches |
| `ALTER TABLE ... UPDATE` | Rewrites the affected columns of affected parts | Rare bulk corrections |
| `ALTER TABLE ... DELETE` | Rewrites affected parts | Rare bulk purges |
| `DELETE FROM` | Marks rows, cleans up at merge | Occasional deletes |

- **Why heavy:** changing one row can mean rewriting a very large part.
- **Watch:** `system.mutations` where `is_done = 0`.

---

## 5. Upsert the ClickHouse way

```bash
bash scripts/ch.sh sql/03_upsert.sql
```

Expected with `FINAL`:

```text
order_id  status  amount  version  is_deleted
1         PAID    100     2        0
```

- Update or delete = **insert a newer version**.
- Deduplication happens at merge time, at no guaranteed moment.
- `FINAL` gives the correct answer now, at some read cost.

---

## 6. Parquet ingestion and compression

Load six months of NYC Yellow Taxi data (hundreds of MB to download):

```bash
bash scripts/ch.sh sql/04_load.sql
```

Measure speed and compression:

```bash
bash scripts/ch.sh sql/05_metrics.sql
```

Result from the test run:

| Metric | Value |
|---|---|
| Rows loaded | 20,016,305 |
| Load time | 24 s (about 834 thousand rows/s) |
| Peak memory | 508 MiB |
| Uncompressed size | 800 MiB |
| On disk | 337 MiB (**2.4x**) |

| Column | On disk | Ratio | Why |
|---|---|---|---|
| `PULocationID` | 191 KiB | 204x | First in `ORDER BY`, so equal values sit together |
| `pickup_datetime` | 25 MiB | 3.1x | Second in `ORDER BY`, with `Delta` codec |
| `DOLocationID` | 28 MiB | 1.4x | Not in the sorting key |
| `trip_distance` | 56 MiB | 1.4x | `Float32` with the default codec |

- **Lesson:** the sorting key drives compression as well as speed.
- The load time includes the download.
- Trying `ZSTD` codecs on the amount and distance columns may shrink them further (**predicted**, not tested).
- Insert large batches, not row by row.

---

## 7. Real-time rollup

```bash
bash scripts/ch.sh sql/06_rollup.sql
```

Expected: `after_insert` is exactly 2 more than `before_insert`.

```text
before_insert  20016305
after_insert   20016307
```

```mermaid
%%{init: {'theme':'neutral','themeVariables':{'fontSize':'20px'}}}%%
flowchart LR
    A[INSERT into trips] --> B[Materialized View]
    B --> C[trips_hourly]
    C --> D[Dashboard query]
```

- The view sees **only new inserts**, so the script backfills once.
- It does not react to mutations or deletes on `trips`.
- Always re-aggregate on read (`sum`, `uniqMerge`), because merges are asynchronous.
- On a live system, plan the backfill so rows are not counted twice.

---

## 8. Query performance and profiling

Run the test queries:

```bash
bash scripts/ch.sh sql/07_queries.sql
```

Profile them:

```bash
bash scripts/ch.sh sql/08_profile.sql
```

Result from the test run (20 million rows):

| Test | ms | Rows read | Granules | Peak memory |
|---|---|---|---|---|
| q1 full scan `GROUP BY` | 168 | 20.02 million | 2457 | 6.69 MiB |
| q2 key filter | 11 | 1.01 million | 127 | 3.50 MiB |
| q3 non-key filter | 54 | 20.02 million | 2454 | 2.23 MiB |
| q4 `uniqExact` | 2580 | 20.02 million | 2457 | 1.78 GiB |
| q5 `uniq` | 184 | 20.02 million | 2457 | 5.50 MiB |

In `EXPLAIN indexes = 1`, read the `PrimaryKey` block:

| Filter | Granules | Meaning |
|---|---|---|
| `PULocationID = 132` | `127/2455` | Index skips about 95% |
| `DOLocationID = 132` | `2454/2454` | No help from the sorting key |

- The `Statistics` block runs first and removed only 2 to 3 granules here.
- `uniq` was about 14x faster than `uniqExact`, with about 0.2% difference (19,958,482 vs 20,002,244).
- Select only the columns you need. Avoid `SELECT *`.

---

## 9. Tuning: fix the slow filter

```bash
bash scripts/ch.sh sql/09_tuning.sql
```

Result from the test run:

| Query on `DOLocationID = 132` | ms | Rows read | Granules |
|---|---|---|---|
| Without projection | 54 | 20,016,301 | 2454 |
| With projection | 10 | 335,899 | 44 |

- The plan shows `ReadFromMergeTree (p_by_dropoff)`.
- A projection costs extra disk and insert work. Add one only for frequent queries.

---

## 10. Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| `setrlimit` or `ulimit` error on `podman run` | Host limit below 65536 | Check `ulimit -Hn`, then lower or remove `--ulimit` |
| `"/" is not a shared mount` warning | Common on WSL rootless | Safe to ignore for this lab |
| CLI warns about delay accounting or max threads | WSL kernel and container limits | Safe to ignore for this lab |
| `08_profile.sql` shows no rows | Queries ran over 10 minutes ago | Run `07_queries.sql` again |
| Container name `ch` in use | Old container exists | `podman rm -f ch` |
| `curl` ping fails | Still starting or crashed | `podman logs ch` |
| Authentication failed | Old volume or different password | `podman rm -f ch && podman volume rm chdata`, then start again |
| Download fails or HTTP 403 | Network, proxy or source limit | Use the local-file fallback below |
| `MEMORY_LIMIT_EXCEEDED` | WSL RAM too small (`uniqExact` peaked at 1.78 GiB) | Give WSL more RAM, or load fewer months: `{01..02}` |
| `bash\r: No such file` | Windows line endings | `sed -i 's/\r$//' scripts/ch.sh` |

### Local-file fallback

Download the files:

```bash
mkdir -p data && for m in 01 02 03 04 05 06; do curl -fL -o data/yellow_$m.parquet https://d37ci6vzurychx.cloudfront.net/trip-data/yellow_tripdata_2024-$m.parquet; done
```

Copy them into the container:

```bash
for f in data/*.parquet; do podman cp "$f" ch:/var/lib/clickhouse/user_files/; done
```

Load from the local files:

```bash
sed "s#url('https://[^']*', 'Parquet')#file('yellow_*.parquet', 'Parquet')#" sql/04_load.sql > sql/04_load_local.sql && bash scripts/ch.sh sql/04_load_local.sql
```

---

## 11. Cheat sheet

| Need | Command or SQL |
|---|---|
| CLI | `bash scripts/ch.sh` |
| Logs | `podman logs -f ch` |
| Live stats | `podman stats ch` |
| Table DDL | `SHOW CREATE TABLE trips` |
| Parts | `SELECT partition, name, rows FROM system.parts WHERE table='trips' AND active` |
| Running queries | `SHOW PROCESSLIST` |
| Flush logs | `SYSTEM FLUSH LOGS` |
| Index use | `EXPLAIN indexes = 1 SELECT ...` |
| Drop a month | `ALTER TABLE trips DROP PARTITION 202401` |

---

## 12. Clean the environment

Removes the container, data volume and image:

```bash
podman rm -f ch; podman volume rm chdata; podman rmi docker.io/clickhouse/clickhouse-server:26.8
```

Verify (no `ch`, `chdata` or ClickHouse image should be listed):

```bash
podman ps -a; podman volume ls; podman images
```

Remove the lab folder:

```bash
cd .. && rm -rf clickhouse-poc
```
