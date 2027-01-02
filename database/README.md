# CampusRide database

## File guide

- `FINAL_HANDOFF.md` summarizes the database handoff, completed work, and
  remaining verification and import blockers.
- `README.md` documents the schema, installation and test procedures, backend
  database contract, and CSV mapping and validation rules.
- `schema.sql` creates the 15-table MySQL schema, including its keys,
  constraints, and indexes.
- `migration_add_notification_feed_index.sql` adds the student notification
  feed index to an existing database when the read-only verifier reports it
  missing. It is a one-time migration.
- `migration_add_coordinate_range_checks.sql` adds geographic coordinate
  range checks to existing `stops` and `live_tracking` tables after preflight.
- `migration_add_tracking_speed_check.sql` adds a nonnegative-speed check to
  existing `live_tracking` tables after preflight.
- `migration_add_tracking_time_report_index.sql` adds the time-leading
  tracking index for bounded daily/monthly reports when no equivalent index
  exists and the workload justifies its write/storage cost.
- `tracking_queries.sql` contains read-only latest-per-bus and stale/missing
  GPS queries with driver-bound parameters.
- `operational_reports.sql` contains read-only bus tracking, route-stop,
  assignment, and daily/monthly tracking summaries.
- `verify_operational_integrity.sql` reports duplicate candidates, missing
  relationships, entities without assignment history, and schedule coverage
  gaps. Bind a time range for its duplicate GPS sample scan; review findings
  rather than treating every row as a violation.
- `test_crud.sql` contains fictional CRUD and integrity-constraint smoke tests
  in a transaction that is rolled back.
- `verify_schema_readonly.sql` contains SELECT-only checks of MySQL version,
  schema and table metadata, columns, keys, indexes, CHECK constraints, and
  character sets/collations, plus required-index checks.
- `verify_tracking_data.sql` counts out-of-range coordinates, negative speeds,
  and tracking timestamps later than the current MySQL session time. Run it
  only after confirming both referenced tables exist.
- `verify_operational_integrity.sql` and `operational_reports.sql` reference
  the schema tables directly; run them after the schema verifier confirms the
  required tables.
- `verify_import_readiness.sql` contains five SELECT-only checks comparing
  source route, stop, driver, route-stop, and schedule values with database
  records.
- `verify_routes.sql` checks exact route-code matches for source routes.
- `verify_stops.sql` reports exact stop-name matches as candidates; a name
  match alone does not confirm physical identity.
- `verify_drivers.sql` reports exact driver-name matches as candidates;
  authoritative details are needed to confirm identity.
- `verify_route_stops.sql` compares source route/stop labels and sequence
  with database route-stop relationships and order.
- `verify_schedules.sql` compares source schedule times with existing
  route-stop schedules.
- `verify_eta_dry_run.py` validates route and ETA CSV structure and values
  offline, including route sequence continuity, ETA target-order conversion,
  and target-label matching. It does not connect to the database.

The verification SQL files are SELECT-only; they do not import CSV data or
modify the database. No importer is included in this folder.
The queries in `tracking_queries.sql` and `operational_reports.sql` are also
SELECT-only; bind their parameters using the application database driver.

## Installation, configuration, and tests

### Compatibility and fresh installation

- MySQL **8.0.16 or later** is required. Earlier MySQL releases parse but do
  not enforce `CHECK` constraints; this schema relies on them for positive
  route-stop order and ETA field validation. MariaDB compatibility has not
  been established.
- All 15 tables use InnoDB. The database is created with the `utf8mb4`
  character set. No collation is hard-coded: a fresh installation inherits
  the MySQL server's default `utf8mb4` collation consistently across tables.
  Review and record the selected collation for the deployment. If
  `campusride_db` already exists, `CREATE DATABASE IF NOT EXISTS` does not
  change its character set or collation.
- `schema.sql` creates and selects `campusride_db`, then creates tables in
  parent-before-child order. Apply it only to a new, empty database on the
  intended local/development MySQL instance. `CREATE TABLE IF NOT EXISTS`
  does not migrate or reconcile existing definitions.
- For an existing installation, first run `verify_schema_readonly.sql`.
  Confirm `notifications` is `PRESENT`; if the student-feed index check
  reports `MISSING`, review and apply
  [`migration_add_notification_feed_index.sql`](./migration_add_notification_feed_index.sql)
  once in the intended environment. The script is not rerunnable. It adds an
  index only and does not change rows; as with other MySQL DDL, it may take
  metadata locks and auto-commits. Do not run it when the equivalent index is
  already present.
- For bounded daily/monthly tracking reports, the schema includes
  `idx_tracking_recorded_time_trip (recorded_at, trip_id)`. This complements
  `idx_tracking_trip_time (trip_id, recorded_at)`: the latter supports
  per-trip history/latest lookups, while the time-leading index supports
  report date-range scans and the bounded duplicate-sample audit. For an
  existing installation, use the index result
  in `verify_schema_readonly.sql`; apply
  [`migration_add_tracking_time_report_index.sql`](./migration_add_tracking_time_report_index.sql)
  only if no equivalent leading-column index exists and those reports justify
  the added storage and tracking-write cost. The migration changes index
  metadata only, may take metadata locks, and auto-commits. To roll it back,
  run `ALTER TABLE live_tracking DROP INDEX idx_tracking_recorded_time_trip;`
  only after confirming no dependent workload needs it.
- The schema constrains stop and live-tracking coordinates to latitude
  `-90..90` and longitude `-180..180`. Stop coordinates remain independently
  nullable; live-tracking coordinates are required. For an existing
  installation, confirm all four coordinate checks are
  `PRESENT_AND_ENFORCED` in `verify_schema_readonly.sql`. If all are missing,
  first run the preflight queries below and require both counts to be zero,
  then review and apply
  [`migration_add_coordinate_range_checks.sql`](./migration_add_coordinate_range_checks.sql)
  once. If only some checks are missing, do not run the whole migration;
  review and apply only the missing constraints. Out-of-range legacy values
  must be corrected through an approved data process, not deleted or
  normalized by this migration.

  ```sql
  SELECT COUNT(*) AS invalid_stop_coordinate_rows
  FROM stops
  WHERE (latitude IS NOT NULL AND latitude NOT BETWEEN -90 AND 90)
     OR (longitude IS NOT NULL AND longitude NOT BETWEEN -180 AND 180);

  SELECT COUNT(*) AS invalid_tracking_coordinate_rows
  FROM live_tracking
  WHERE latitude NOT BETWEEN -90 AND 90
     OR longitude NOT BETWEEN -180 AND 180;
  ```

  The migration changes no row data, but its DDL auto-commits and may take
  metadata locks. To roll back, drop the named checks:

  ```sql
  ALTER TABLE stops
      DROP CHECK chk_stops_latitude_range,
      DROP CHECK chk_stops_longitude_range;

  ALTER TABLE live_tracking
      DROP CHECK chk_live_tracking_latitude_range,
      DROP CHECK chk_live_tracking_longitude_range;
  ```

  Dropping them removes validation; it does not restore or change row data.
- `live_tracking.speed` is optional, but when supplied it must be nonnegative.
  For an existing installation, confirm
  `chk_live_tracking_speed_nonnegative` is `PRESENT_AND_ENFORCED` in
  `verify_schema_readonly.sql` and check its full CHECK-constraint result set
  for an equivalent rule under another name. If absent, run the preflight
  below and require a zero count before reviewing and applying
  [`migration_add_tracking_speed_check.sql`](./migration_add_tracking_speed_check.sql)
  once. Correct any negative legacy values through an approved data process;
  the migration does not update or delete records. Its DDL auto-commits and
  may take metadata locks. To roll back, run
  `ALTER TABLE live_tracking DROP CHECK chk_live_tracking_speed_nonnegative;`.
  This removes the constraint only.

  ```sql
  SELECT COUNT(*) AS negative_tracking_speed_rows
  FROM live_tracking
  WHERE speed < 0;
  ```

For SQLTools, create/select a connection to the intended **local disposable**
MySQL server, with database `campusride_db`, host `127.0.0.1`, port `3306`,
username supplied by the administrator, and password entered into the
extension's secret storage/prompt. Open `database/schema.sql` and run the
whole file using SQLTools' **Run Query** command. Confirm the active
connection before execution. Do not use the test connection instructions on
a production or shared server.

Do not use a terminal, MySQL command-line client, Python database driver, or
any connection outside SQLTools for this project workflow. The schema and test
SQL are reviewed in this repository, but live schema or test execution requires
a separately confirmed SQLTools connection and explicit approval for each
database operation.

### Privileges and application connection

- Schema installation account: permission to create the database and tables,
  indexes, and foreign keys (typically `CREATE` and `REFERENCES` privileges
  as required by the MySQL deployment).
- Runtime application account: grant only the needed `SELECT`, `INSERT`,
  `UPDATE`, and `DELETE` privileges on `campusride_db` tables. Do not use the
  setup account from the backend and do not grant runtime DDL unless a
  separately reviewed migration process requires it.
- Read-only verification needs visibility of `campusride_db` metadata in
  `information_schema`; the account must have enough privileges to see the
  schema objects being verified.
- The backend developer should use configuration/environment placeholders,
  not credentials committed to this repository:

  | Setting | Placeholder / value |
  | --- | --- |
  | `DB_HOST` | `127.0.0.1` for local development; deployment host supplied by operator |
  | `DB_PORT` | `3306` unless the operator configures another port |
  | `DB_NAME` | `campusride_db` |
  | `DB_USER` | deployment-provided least-privilege application account |
  | `DB_PASSWORD` | read from environment/secret manager; never commit |
  | Character set | `utf8mb4` |
  | TLS | enable and validate certificates when required by deployment |

Use the backend's maintained MySQL driver and parameterized statements. No
driver, backend connection pool, API route, or ORM is implemented in this
database folder.

### Test procedure

The test script creates a test-only stored procedure and performs writes,
constraint probes, and deletes. Run it **only on a fresh disposable MySQL
instance** (never the live/shared database). The test account needs ordinary CRUD permissions and
`CREATE ROUTINE`/`ALTER ROUTINE` for the procedure. After applying
`schema.sql` to a separately confirmed disposable instance, open
`database/test_crud.sql` in VS Code and run the whole file using SQLTools'
**Run Query** command. Do not run it on the existing/shared
`CampusRide MySQL` connection unless that connection has been explicitly
approved as a fresh disposable test database.

Expected output includes `PASS` for duplicate primary/unique values,
`NOT NULL`, coordinate and nonnegative-speed checks, route-stop and ETA
`CHECK` values, schedule/ETA uniqueness, invalid/deleted foreign-key parents,
notification-feed, route-stop, tracking-history, bus/route/assignment summary,
daily/monthly activity, schedule-coverage, stale-time, and future-time probes,
updated/deleted-row results, and zero demo rows after rollback. A MySQL error,
missing PASS result, or nonzero fixture count is a failed test; retain the
output and resolve it before handoff. Closing the connection before commit
also rolls back the fixture transaction. A failed run may leave the test-only
procedure behind; rerunning the script removes that routine first. Do not
grant the test account access to shared or production systems.

For SQLTools, connect only to the same disposable instance, open
`database/test_crud.sql`, and use **Run Query** on the whole script only if the
installed SQLTools MySQL driver supports the MySQL client `DELIMITER` command
and multi-statement scripts. If SQLTools cannot execute the procedure safely,
mark CRUD execution **PENDING**; do not substitute another database tool.
To verify a deployed schema read-only, use a separately selected connection,
open `database/verify_schema_readonly.sql`, and run the whole file; inspect
all ten result sets. After confirming `stops` and `live_tracking` are present,
run `verify_tracking_data.sql` separately. The import-readiness SQL files are
also read-only but can reveal database mapping data, so run them only with
authorization.
After confirming the full schema is present, run
`verify_operational_integrity.sql` for orphan, duplicate-candidate,
assignment-history, and schedule-coverage checks. Run `operational_reports.sql`
with bounded time parameters for operational summaries. Both files are
read-only; inspect findings in context rather than treating advisory rows as
automatic data errors.

No persistent seed script is included: the transactional test fixtures are
fictional, clearly marked, and rolled back. This avoids leaving demo records
in the target database or implying that unresolved CDGI source records have
been mapped.

## Tables and relationships

| Table | Purpose and relationships |
| --- | --- |
| `admins` | Admin identity and authentication fields. |
| `students` | Student identity and contact/profile fields. |
| `drivers` | Driver identity, phone, and license details. |
| `buses` | Bus identity, registration, capacity, and status. |
| `routes` | Route names and unique route codes. |
| `stops` | Stop names and optional address/coordinates. |
| `route_stops` | Joins routes to stops and stores each stop's route order. |
| `bus_assignments` | Associates a bus, driver, and route for an assignment date. |
| `trips` | Trip records linked to a bus assignment. |
| `live_tracking` | Location updates linked to trips. |
| `notifications` | Notification content with optional student/admin references. |
| `student_transit_preferences` | One preference row per student. `student_id` references `students`; the optional route/stop pair references `route_stops`. |
| `route_stop_schedules` | Schedule per route stop and schedule kind. The route/stop pair references `route_stops`. |
| `eta_import_batches` | Records the source filename, parsed source row count, and import timestamp for an ETA batch. It has no foreign keys. |
| `eta_training_observations` | Stores ETA observations. Each row references an import batch, a route, and a canonical route/stop order. |

Every foreign key in the four added tables explicitly uses
`ON DELETE RESTRICT ON UPDATE RESTRICT`. Parent rows cannot be deleted or
updated while referenced. The `eta_import_batches` table itself has no foreign
key; its child relationship is `eta_training_observations.batch_id`.
Foreign keys in the original eleven tables omit an action clause and therefore
use InnoDB's default restrictive behavior (`NO ACTION`, equivalent to
`RESTRICT` for these immediate checks). No relationship uses cascading
deletes or updates.

The table creation order and dependency graph are:

1. Independent parents: `admins`, `students`, `drivers`, `buses`, `routes`,
   `stops`, `eta_import_batches`.
2. `route_stops` depends on `routes` and `stops`.
3. `bus_assignments` depends on `buses`, `drivers`, and `routes`;
   `student_transit_preferences` depends on `students` and optionally a
   `(route_id, stop_id)` row in `route_stops`; `route_stop_schedules`
   depends on `route_stops`.
4. `trips` depends on `bus_assignments`; `notifications` optionally depends
   on `students` and `admins`.
5. `live_tracking` depends on `trips`; `eta_training_observations` depends on
   `eta_import_batches`, `routes`, and `(route_id, stop_order)` in
   `route_stops`.

### Core table columns, keys, and indexes

`NULL` means nullable; columns without a stated default have no explicit
default. `AUTO_INCREMENT` columns are primary keys unless otherwise noted.

| Table | Columns | Primary / foreign keys | Unique constraints and indexes |
| --- | --- | --- | --- |
| `admins` | `admin_id INT AUTO_INCREMENT`; `full_name VARCHAR(100) NOT NULL`; `email VARCHAR(150) NOT NULL`; `password_hash VARCHAR(255) NOT NULL`; `created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP` | PK `admin_id` | UNIQUE `email` |
| `students` | `student_id INT AUTO_INCREMENT`; `roll_number VARCHAR(50) NOT NULL`; `full_name VARCHAR(100) NOT NULL`; `email VARCHAR(150) NULL`; `phone VARCHAR(15) NULL`; `department VARCHAR(100) NULL`; `year_of_study INT NULL`; `created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP` | PK `student_id` | UNIQUE `roll_number`; UNIQUE `email` |
| `drivers` | `driver_id INT AUTO_INCREMENT`; `full_name VARCHAR(100) NOT NULL`; `phone VARCHAR(15) NOT NULL`; `license_number VARCHAR(50) NOT NULL`; `status VARCHAR(20) NULL DEFAULT 'Active'`; `created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP` | PK `driver_id` | UNIQUE `license_number` |
| `buses` | `bus_id INT AUTO_INCREMENT`; `bus_number VARCHAR(30) NOT NULL`; `registration_number VARCHAR(30) NOT NULL`; `capacity INT NOT NULL`; `status VARCHAR(30) NULL DEFAULT 'Active'`; `created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP` | PK `bus_id` | UNIQUE `bus_number`; UNIQUE `registration_number` |
| `routes` | `route_id INT AUTO_INCREMENT`; `route_name VARCHAR(100) NOT NULL`; `route_code VARCHAR(30) NOT NULL`; `start_location VARCHAR(150) NULL`; `end_location VARCHAR(150) NULL`; `status VARCHAR(30) NULL DEFAULT 'Active'`; `created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP` | PK `route_id` | UNIQUE `route_code` |
| `stops` | `stop_id INT AUTO_INCREMENT`; `stop_name VARCHAR(100) NOT NULL`; `address VARCHAR(255) NULL`; `latitude DECIMAL(10,7) NULL`; `longitude DECIMAL(10,7) NULL`; `status VARCHAR(30) NULL DEFAULT 'Active'` | PK `stop_id` | CHECK latitude `-90..90` and longitude `-180..180`; no declared unique key or secondary index |
| `route_stops` | `route_id INT NOT NULL`; `stop_id INT NOT NULL`; `stop_order INT NOT NULL`; `estimated_minutes INT NULL` | Composite PK `(route_id, stop_id)`; FKs to `routes(route_id)` and `stops(stop_id)` | UNIQUE `(route_id, stop_order)`; CHECK `stop_order >= 1` |
| `bus_assignments` | `assignment_id INT AUTO_INCREMENT`; `bus_id INT NOT NULL`; `driver_id INT NOT NULL`; `route_id INT NOT NULL`; `assignment_date DATE NOT NULL`; `status VARCHAR(30) NULL DEFAULT 'Active'` | PK `assignment_id`; FKs to `buses`, `drivers`, `routes` | No declared unique key. InnoDB supplies indexes needed by the foreign keys where absent. |
| `trips` | `trip_id INT AUTO_INCREMENT`; `assignment_id INT NOT NULL`; `start_time DATETIME NULL`; `end_time DATETIME NULL`; `trip_status VARCHAR(30) NULL DEFAULT 'Scheduled'` | PK `trip_id`; FK to `bus_assignments(assignment_id)` | No declared unique key; FK-supporting index |
| `live_tracking` | `tracking_id BIGINT AUTO_INCREMENT`; `trip_id INT NOT NULL`; `latitude DECIMAL(10,7) NOT NULL`; `longitude DECIMAL(10,7) NOT NULL`; `speed DECIMAL(6,2) NULL`; `recorded_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP` | PK `tracking_id`; FK to `trips(trip_id)` | CHECK latitude `-90..90`, longitude `-180..180`, and speed nonnegative when present; `idx_tracking_trip_time (trip_id, recorded_at)`; `idx_tracking_recorded_time_trip (recorded_at, trip_id)` |
| `notifications` | `notification_id INT AUTO_INCREMENT`; `student_id INT NULL`; `admin_id INT NULL`; `title VARCHAR(150) NOT NULL`; `message TEXT NOT NULL`; `notification_type VARCHAR(50) NULL`; `created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP`; `read_at DATETIME NULL` | PK `notification_id`; optional FKs to `students(student_id)` and `admins(admin_id)` | `idx_notifications_student_feed (student_id, created_at, notification_id)`; FK-supporting indexes |

All FK column and referenced column types in the schema match, including
integer signedness and composite-key order. Referenced columns are primary or
unique keys. No cross-table ID type conversion is needed by this design.
InnoDB creates supporting indexes for foreign keys when no suitable index
exists; see `verify_schema_readonly.sql` to inspect the effective indexes on a
live installation.

The schema intentionally does not define business rules beyond its declared
keys/checks. Stop names need not be unique, and no unique active bus/driver
assignment rule, trip time ordering, notification recipient rule, or logical
ETA duplicate key has been provided. Obtain the backend/product contract
before adding such constraints.

## Column definitions

`NOT NULL` and `NULL` below describe the target schema in `schema.sql`; they
are not claims about the current live database. Primary-key columns are
non-null.

### `student_transit_preferences`

| Column | Type | Nullability | Default / behavior |
| --- | --- | --- | --- |
| `student_id` | `INT` | `NOT NULL` | Primary key; FK to `students(student_id)` |
| `preferred_route_id` | `INT` | `NULL` | Optional route component |
| `boarding_stop_id` | `INT` | `NULL` | Optional stop component |
| `preferred_shift` | `VARCHAR(20)` | `NULL` | — |
| `alert_window_minutes` | `SMALLINT UNSIGNED` | `NULL` | — |
| `push_enabled` | `BOOLEAN` | `NOT NULL` | `TRUE` |
| `sms_enabled` | `BOOLEAN` | `NOT NULL` | `TRUE` |
| `guardian_alerts_enabled` | `BOOLEAN` | `NOT NULL` | `FALSE` |
| `guardian_phone` | `VARCHAR(20)` | `NULL` | — |
| `traffic_alerts_enabled` | `BOOLEAN` | `NOT NULL` | `TRUE` |
| `updated_at` | `TIMESTAMP` | `NOT NULL` | `CURRENT_TIMESTAMP`; updates on row update |

CHECK: `preferred_route_id` and `boarding_stop_id` must both be NULL or both be
non-NULL. No additional Boolean CHECK constraints are specified.

### `route_stop_schedules`

| Column | Type | Nullability | Default / behavior |
| --- | --- | --- | --- |
| `route_id` | `INT` | `NOT NULL` | Composite primary key; FK to `route_stops` |
| `stop_id` | `INT` | `NOT NULL` | Composite primary key; FK to `route_stops` |
| `schedule_kind` | `ENUM('MorningPickup','EveningDropoff')` | `NOT NULL` | Composite primary key |
| `scheduled_time` | `TIME` | `NOT NULL` | — |

### `eta_import_batches`

| Column | Type | Nullability | Default / behavior |
| --- | --- | --- | --- |
| `batch_id` | `INT` | `NOT NULL` | Auto-increment primary key |
| `source_filename` | `VARCHAR(255)` | `NOT NULL` | — |
| `source_row_count` | `INT UNSIGNED` | `NOT NULL` | Parsed nonblank data records, excluding header |
| `imported_at` | `TIMESTAMP` | `NOT NULL` | `CURRENT_TIMESTAMP` |

### `eta_training_observations`

| Column | Type | Nullability | Default / behavior |
| --- | --- | --- | --- |
| `observation_id` | `BIGINT` | `NOT NULL` | Auto-increment primary key |
| `batch_id` | `INT` | `NOT NULL` | FK to `eta_import_batches` |
| `source_row_number` | `INT UNSIGNED` | `NOT NULL` | 1-based parsed data-record number |
| `route_id` | `INT` | `NOT NULL` | FK to `routes` and `route_stops` |
| `shift` | `VARCHAR(10)` | `NULL` | — |
| `current_stop_sequence_source` | `SMALLINT UNSIGNED` | `NULL` | — |
| `target_stop_sequence_source` | `SMALLINT UNSIGNED` | `NULL` | — |
| `target_stop_order_canonical` | `INT` | `NOT NULL` | Canonical route-stop order |
| `target_stop_name_source` | `VARCHAR(100)` | `NULL` | — |
| `scheduled_arrival_time` | `TIME` | `NULL` | — |
| `time_of_day_category` | `VARCHAR(20)` | `NULL` | — |
| `day_of_week` | `VARCHAR(9)` | `NULL` | CHECK allows Monday–Saturday |
| `distance_to_target_km` | `DECIMAL(5,2)` | `NULL` | CHECK when present: nonnegative |
| `current_speed_kmph` | `DECIMAL(4,1)` | `NULL` | CHECK when present: nonnegative |
| `historical_avg_time_mins` | `DECIMAL(5,1)` | `NULL` | CHECK when present: nonnegative |
| `traffic_level` | `TINYINT UNSIGNED` | `NULL` | No narrower range CHECK |
| `stops_remaining_count` | `SMALLINT UNSIGNED` | `NULL` | — |
| `weather_condition` | `VARCHAR(20)` | `NULL` | — |
| `dwell_time_at_last_stop_mins` | `DECIMAL(4,2)` | `NULL` | CHECK when present: nonnegative |
| `previous_stop_delay_mins` | `DECIMAL(5,2)` | `NULL` | Signed |
| `special_event_flag` | `BOOLEAN` | `NULL` | No additional Boolean CHECK |
| `actual_eta_minutes` | `DECIMAL(5,2)` | `NOT NULL` | CHECK: nonnegative |
| `delay_minutes` | `DECIMAL(5,2)` | `NULL` | Signed |

`source_row_number` has a CHECK requiring a value of at least 1 because the
approved import convention is 1-based numbering and `UNSIGNED` alone permits
zero. The weekday CHECK is Monday–Saturday, matching the profiled ETA dataset.
Exact vocabularies and tighter numeric bounds are not defined here.

## Keys and indexes

- `student_transit_preferences`: primary key on `student_id`; explicitly named
  supporting index on `(preferred_route_id, boarding_stop_id)` for its
  composite foreign key.
- `route_stop_schedules`: primary key `(route_id, stop_id, schedule_kind)`;
  its leading `(route_id, stop_id)` columns support its composite foreign key.
- `eta_import_batches`: primary key on `batch_id`.
- `eta_training_observations`: unique key `(batch_id, source_row_number)`;
  approved index `(route_id, shift, day_of_week)`; explicitly named supporting
  index `(route_id, target_stop_order_canonical)` for its composite FK.
- `notifications`: `idx_notifications_student_feed
  (student_id, created_at, notification_id)` supports the documented
  student-specific notification history query, including its newest-first
  ordering and stable ID tie-breaker. The leading `student_id` also supports
  that foreign key.
- `live_tracking`: `idx_tracking_trip_time (trip_id, recorded_at)` supports
  per-trip latest-point lookups and ordered tracking history. InnoDB stores
  the primary key with each secondary-index record, supporting the
  `tracking_id` tie-breaker. `idx_tracking_recorded_time_trip
  (recorded_at, trip_id)` supports the bounded time-range filters used by the
  daily/monthly reports and duplicate-sample audit; it is not a substitute for
  the trip-leading index.

The ETA unique key also supports the `batch_id` FK, and the approved
route/shift/day index supports the single-column `route_id` FK. The
route/stop-order composite FK needs its own supporting index. Parent references
are supported by `route_stops` primary key `(route_id, stop_id)` and unique key
`(route_id, stop_order)`.

`schema.sql` creates the notification-feed and tracking indexes on fresh
installs. Existing installations need the separately reviewed,
`migration_add_notification_feed_index.sql` and
`migration_add_tracking_time_report_index.sql` only when the verifier reports
the corresponding leading columns missing and the workload requires them.
`CREATE TABLE IF NOT EXISTS` does not add indexes to an existing table. Both
migrations are one-time DDL, may take metadata locks, and auto-commit. The
time-leading index increases storage and write cost; review report frequency
and table size before applying it. No new route, stop, driver, bus, or schedule
index is justified by the current query patterns. The verifier checks all
three required index patterns.

### Route-stop order constraint status

The target `schema.sql` defines `CHECK (stop_order >= 1)` because route-stop
order is a positive, 1-based sequence. This constraint applies only when
creating the target table; it has not been applied to the live database.
MySQL enforces CHECK constraints starting with 8.0.16, but the exact live
server version and existing live data/constraints remain **NOT VERIFIED**.

## Backend CRUD and operational contract

Use prepared parameters (`?` below is the driver's placeholder syntax) and
return generated IDs from insert calls. Keep parent/child writes in a
transaction when they form one operation. Handle duplicate-key errors,
foreign-key violations, missing-row updates/deletes, and connection failures
explicitly in the backend.

```sql
-- Create or update a bus using a resolved, validated ID.
INSERT INTO buses (bus_number, registration_number, capacity)
VALUES (?, ?, ?);

UPDATE buses
SET bus_number = ?, registration_number = ?, capacity = ?, status = ?
WHERE bus_id = ?;

-- Assign/reassign an existing driver and bus to an existing route.
INSERT INTO bus_assignments (bus_id, driver_id, route_id, assignment_date)
VALUES (?, ?, ?, ?);

UPDATE bus_assignments
SET bus_id = ?, driver_id = ?, route_id = ?, assignment_date = ?, status = ?
WHERE assignment_id = ?;

-- Create a route; use the driver's insert ID for subsequent child rows.
INSERT INTO routes (route_name, route_code, start_location, end_location)
VALUES (?, ?, ?, ?);

-- Create a stop and attach it to the route at a unique 1-based position.
INSERT INTO stops (stop_name, address, latitude, longitude)
VALUES (?, ?, ?, ?);

INSERT INTO route_stops (route_id, stop_id, stop_order, estimated_minutes)
VALUES (?, ?, ?, ?);

-- Change a route's stop sequence without conflicting with current unique
-- (route_id, stop_order) values. For a reorder, use collision-free temporary
-- positions and perform the full change in a transaction.
UPDATE route_stops
SET stop_order = ?, estimated_minutes = ?
WHERE route_id = ? AND stop_id = ?;

-- Read an ordered route with its stops.
SELECT r.route_id, r.route_code, r.route_name, rs.stop_order,
       s.stop_id, s.stop_name, rs.estimated_minutes
FROM routes AS r
JOIN route_stops AS rs ON rs.route_id = r.route_id
JOIN stops AS s ON s.stop_id = rs.stop_id
WHERE r.route_id = ?
ORDER BY rs.stop_order;

-- Create or update the schedule for a route stop and schedule kind.
INSERT INTO route_stop_schedules (route_id, stop_id, schedule_kind, scheduled_time)
VALUES (?, ?, ?, ?);

UPDATE route_stop_schedules
SET scheduled_time = ?
WHERE route_id = ? AND stop_id = ? AND schedule_kind = ?;

-- Start a trip for an existing assignment; update status/times as it progresses.
INSERT INTO trips (assignment_id, start_time, trip_status)
VALUES (?, ?, ?);

UPDATE trips
SET end_time = ?, trip_status = ?
WHERE trip_id = ?;

-- Update a location sample for an existing trip.
INSERT INTO live_tracking (trip_id, latitude, longitude, speed, recorded_at)
VALUES (?, ?, ?, ?, UTC_TIMESTAMP());

-- Retrieve recent GPS history for a resolved trip.
SELECT tracking_id, latitude, longitude, speed, recorded_at
FROM live_tracking
WHERE trip_id = ?
ORDER BY recorded_at DESC, tracking_id DESC
LIMIT ?;

-- Retrieve the most recent GPS point for each active trip.
-- Supply the backend-approved assignment/trip status values as parameters.
WITH active_trips AS (
    SELECT ba.bus_id, ba.assignment_id, t.trip_id
    FROM bus_assignments AS ba
    JOIN trips AS t ON t.assignment_id = ba.assignment_id
    WHERE ba.status = ?
      AND t.trip_status = ?
), ranked_tracking AS (
    SELECT at.bus_id, at.assignment_id, at.trip_id,
           lt.latitude, lt.longitude, lt.speed, lt.recorded_at,
           ROW_NUMBER() OVER (
               PARTITION BY at.trip_id
               ORDER BY lt.recorded_at DESC, lt.tracking_id DESC
           ) AS location_rank
    FROM active_trips AS at
    JOIN live_tracking AS lt ON lt.trip_id = at.trip_id
)
SELECT bus_id, assignment_id, trip_id, latitude, longitude, speed, recorded_at
FROM ranked_tracking
WHERE location_rank = 1;
```

`tracking_queries.sql` provides a per-bus latest-location lookup and a
no-location/stale-location report for active trips. Both bind assignment and
trip statuses supplied by the backend contract; the stale query also takes a
positive threshold in seconds. The per-bus query seeks the latest point for
each active trip using `idx_tracking_trip_time`, then resolves multiple active
trips per bus by newest timestamp and `tracking_id`. It returns buses that
have a GPS point; the companion query also identifies active-trip buses
without a point or whose newest point exceeds the threshold.

`operational_reports.sql` adds six read-only reports:

- Bus tracking counts, tracked trips, first/last sample times, and average/max
  reported speed for a supplied start-inclusive/end-exclusive time window.
- Stop counts and sequence bounds for every route, including routes with no
  stops.
- Assignment history, distinct counterparties/routes, and rows whose status
  is exactly `Active`, grouped once by bus and once by driver. The schema does
  not constrain the status vocabulary.
- Daily and monthly tracking point, trip, and bus counts for supplied bounded
  time windows.

Bind each `?` with the database driver. Use a consistent session time zone for
timestamp bounds. The two time-window aggregates can use
`idx_tracking_recorded_time_trip`; use `EXPLAIN` with representative ranges
before deciding whether its additional write and storage cost is worthwhile.
Missing/stale GPS detection remains in `tracking_queries.sql`, not duplicated
here.

`verify_operational_integrity.sql` is a SELECT-only operational audit. It
reports exact duplicate assignment/sample candidates, orphan counts across
the schema's foreign-key relationships, buses/drivers with no assignment
history, and route stops missing either schedule kind. Duplicate GPS samples
may be legitimate repeated readings, identical daily assignments are only
candidates, and schedule rows are not required for every route stop by the
schema; review these results rather than treating them as proven data errors.
Bind an inclusive start and exclusive end for the GPS duplicate scan; a
bounded window also allows the time-leading index to limit its input.
The unassigned report means no assignment row of any status exists; it cannot
determine current operational assignment from the unconstrained status field.
Use `verify_tracking_data.sql` for coordinate, speed, and future-timestamp
findings. The existing `verify_schedules.sql` compares source schedule values;
the new integrity audit checks schedule-kind coverage, not source-time
agreement.

No views were added: these reports are read-only query collections over
existing tables, and no existing equivalent view was found.

```sql
-- Update a student's stored preference.
UPDATE student_transit_preferences
SET preferred_route_id = ?, boarding_stop_id = ?,
    alert_window_minutes = ?, updated_at = CURRENT_TIMESTAMP
WHERE student_id = ?;

-- Create a notification and mark it read later.
INSERT INTO notifications (student_id, admin_id, title, message, notification_type)
VALUES (?, ?, ?, ?, ?);

SELECT notification_id, title, message, notification_type, created_at, read_at
FROM notifications
WHERE student_id = ?
ORDER BY created_at DESC, notification_id DESC
LIMIT ?;

UPDATE notifications
SET read_at = CURRENT_TIMESTAMP
WHERE notification_id = ?;

-- Delete only by a resolved primary key; FK-referenced parents are restricted.
DELETE FROM notifications WHERE notification_id = ?;
```

`UTC_TIMESTAMP()` is an example of a UTC timestamp policy; the backend should
standardize connection/session time zones before persisting timestamps.
`live_tracking` stores trip-linked coordinates, optional speed, and a timestamp
with an index on `(trip_id, recorded_at)`. The schema rejects latitude outside
`-90..90`, longitude outside `-180..180`, and negative speed when provided;
stops use the same coordinate ranges while allowing each coordinate
independently to be NULL. Retention, sampling rate, and partitioning are not
specified by the current contract.

The verifier counts out-of-range stored coordinates, negative speeds, and
tracking timestamps later than the MySQL session's `CURRENT_TIMESTAMP()`.
These read-only audits help detect legacy data or writes made while checks
were absent. A dynamic "not in the future" rule is not encoded as a CHECK:
it depends on current time, clock skew, and session-time-zone policy.
Investigate findings rather than automatically rewriting or deleting tracking
history.

The latest-location query returns one row per trip satisfying the supplied
status values, not necessarily one row per bus. The schema does not enforce a
single active assignment or trip per bus, and `status`/`trip_status` values are
not constrained to approved vocabularies. The backend/product owner must agree
on active-status values and any one-active-trip rule before promising one
current location per bus.

`eta_import_batches` and `eta_training_observations` store import provenance
and training observations, respectively. They do not store model versions,
runtime ETA predictions, prediction confidence, or prediction request/result
records. The backend and ML developers must define whether runtime results
need persistence and agree on fields, keys, retention, and transactions before
adding schema.

### Dynamic backend responsibilities

The backend developer should replace hardcoded frontend data with database-backed
reads and mutations. The database contract supports the following operations
only once the corresponding API/authentication requirements are implemented:

- **Authentication and authorization:** load roles and identity relationships
  from `admins`, `students`, and `drivers`; authenticate passwords outside the
  schema using the backend's password-hash mechanism; never expose
  `password_hash`; enforce role-based access before CRUD or live-trip actions.
- **Students:** create/read/update student profiles and create/read/update
  `student_transit_preferences`. Resolve a preference route/stop pair through
  the existing `route_stops` relationship, not by display-name guesses.
- **Drivers and buses:** manage the `drivers`, `buses`, and
  `bus_assignments` tables; assignment changes require a valid bus, driver,
  route, and assignment date.
- **Routes and stops:** fetch ordered routes through `route_stops`, including
  `stop_order` and optional `estimated_minutes`. Create/edit route-stop links
  only with resolved IDs and preserve the unique route/stop and route/order
  relationships.
- **Schedules:** fetch and update `route_stop_schedules` by resolved route,
  stop, and `schedule_kind`; use `MorningPickup` and `EveningDropoff` exactly
  as the ENUM defines.
- **Trips:** create/update `trips` under a valid `bus_assignments` row;
  record start/end times and status according to the agreed backend contract.
- **Live tracking:** insert `live_tracking` rows for an existing trip using
  a validated coordinate/timestamp policy and fetch recent points by
  `(trip_id, recorded_at)`.
- **Notifications:** create/read notifications with optional, validated
  student or admin recipients and explicit read/unread updates.
- **ETA/ML:** import approved observations as a batch plus child observations
  only after mappings and source validation pass. Runtime prediction APIs can
  read the relevant database entities and training tables, but the database
  schema does not currently define a runtime prediction-result table or model
  lifecycle.

The backend should use parameterized queries, least-privilege database users,
transactions for multi-row operations, and explicit handling for duplicate
keys, foreign-key violations, missing rows, invalid CHECK values, and database
connection failures. API field names and units must match the database contract;
do not silently convert source route codes or stop names into database IDs.

The frontend settings payload has no implemented API/database contract.
`student_transit_preferences` can store selected route/stop IDs, shift,
numeric alert window, and notification preferences, but frontend labels/IDs
and units must first be mapped to database IDs and agreed types. The payload's
avatar URL and fleet settings (GPS interval, geofence radius, speed limit)
have no matching columns; do not add them without an approved persistence
requirement.

## CSV import mappings and offline verification

Offline preflight verified these files and headers:

- `cdgi_bus_routes_cleaned.csv` — 419 data rows; 6 columns.
- `cdgi_bus_eta_delay_training_dataset.csv` — 14,040 data rows; 19 columns.

Route CSV headers, exactly as present:

```text
Route
Stop_Sequence
Driver Name
Stop
Morning Pick-up (8:45 AM Arrival)
Evening Drop-off (3:00 PM Departure)
```

ETA CSV headers, exactly as present:

```text
route_id
shift
current_stop_sequence
target_stop_sequence
target_stop_name
scheduled_arrival_time
time_of_day_category
day_of_week
distance_to_target_km
current_speed_kmph
historical_avg_time_mins
traffic_level
stops_remaining_count
weather_condition
dwell_time_at_last_stop_mins
previous_stop_delay_mins
special_event_flag
actual_eta_minutes
delay_minutes
```

### Route CSV mapping limits

- `Route` contains source route codes. Match them to `routes.route_code`, then
  use the verified database `route_id`. Trim outer whitespace only; preserve
  case and punctuation. Do not treat source codes as database IDs.
- The 29 source route codes are `1`–`14`, `16`–`21`, `27`, `30`–`33`, and
  `35`–`38`. Resolve each code independently; a missing code cannot be
  inserted from this CSV because it has no `route_name`.
- The CSV has no `route_name`; it cannot supply the required name for a
  missing route.
- `Stop_Sequence` and `Stop` are source sequence and label, not database stop
  IDs. Confirm stop identity using physical-location evidence; never merge
  stops by name similarity alone.
- The CSV does not provide stop IDs, addresses, or coordinates. Any physical
  stop crosswalk needs a separate authoritative source and review.
- `Driver Name` supports a lookup only. The CSV lacks required driver `phone`
  and `license_number` values. If route assignments are intended,
  `bus_assignments` also requires a bus and assignment date, which are not
  supplied.
- The CSV has no `estimated_minutes` field for `route_stops`; that target
  column is nullable in this schema.
- Convert the two schedule columns using the explicit 12-hour AM/PM format to
  MySQL `TIME`. Map morning to `MorningPickup` and evening to
  `EveningDropoff`. Live route/stop mappings and existing schedule conflicts
  have not been checked.

### ETA CSV mapping limits

- Despite its header `route_id`, the ETA CSV values are source route codes
  matching the route CSV's `Route` values. They are **not confirmed database
  IDs**. Resolve them using `routes.route_code`.
- Preserve `current_stop_sequence` as source sequence data; do not infer
  canonical order from it.
- Preserve `target_stop_sequence` in `target_stop_sequence_source`. The route
  CSV's `Stop_Sequence` is the forward canonical order; offline preflight
  found each route's sequence contiguous from 1 through its stop count `N`.
  Given the approved full-reverse evening direction, resolve only the ETA
  **target** sequence as:

  ```text
  Morning: target_stop_order_canonical = target_stop_sequence
  Evening: target_stop_order_canonical = N + 1 - target_stop_sequence
  ```

  Do not transform `current_stop_sequence`. Before accepting any row, require
  the transformed order to be in `1..N` and the route CSV label at that exact
  `(Route, Stop_Sequence)` to equal `target_stop_name`. Reject mismatches;
  this sequence rule does not establish physical database stop identity.
  Examples from the source files: route `1` has `N=10`; Evening target
  sequence `2` (`RAMCHANDRA NAGAR (PETROL PUMP) BHATIYA`) maps to order `9`,
  while Morning target sequence `10` (`CDGI`) maps to order `10`. Route `2`
  has `N=21`; Evening target sequence `2` (`MUSAKHEDI SQR`) maps to order
  `20`, and sequence `21` (`BANGANGA THANA`) maps to order `1`.
- Map ETA columns as follows: `route_id` is resolved from the source route
  code to the database `routes.route_id`; `shift` maps directly;
  `current_stop_sequence` maps to `current_stop_sequence_source`;
  `target_stop_sequence` maps to `target_stop_sequence_source` plus the
  computed canonical order; `target_stop_name` maps to
  `target_stop_name_source` after the exact route/order label check; and
  `scheduled_arrival_time` maps to `TIME`. The remaining 13 feature/result
  columns map by name to their same-named observation columns, subject to
  type, nullability, range, and CHECK validation. Generate `batch_id`,
  `source_row_number`, and `observation_id` rather than reading them from CSV.
- The dry run must validate all 14,040 rows and report source row number,
  route code and resolved database ID, shift, source and canonical target
  sequences, source target label, expected route CSV label, resolved stop
  crosswalk, and any rejection.
- Completed offline dry run with `verify_eta_dry_run.py`: all 419 route-stop
  rows passed source checks across 29 documented route codes; sequences were
  contiguous, with no duplicate route/order pairs. All 14,040 ETA rows passed
  the documented field checks, including canonical-order range and exact
  route/order label validation (7,020 Morning and 7,020 Evening). All 838
  source schedule values parsed, with no duplicate source schedule keys.
  These results validate source consistency only; they do not resolve live
  database IDs, physical stop identities, or existing schedule conflicts.
- A separate exact-row ETA audit compared all 19 fields across 14,040
  nonblank records and found 0 exact duplicate groups and 0 repeated rows.
  This does not establish whether logical duplicates exist: the source owner
  has not defined a logical ETA key, so logical duplicates remain **NOT
  VERIFIED**.
- `target_stop_name` is a source label, not proof of physical stop identity.
  Resolve the target against a reviewed route/stop crosswalk.
- Generate `source_row_number` as a 1-based parsed data-record ordinal,
  excluding the header and completely blank lines. Set `source_row_count` to
  the number of parsed nonblank records before semantic validation. Do not
  silently discard semantic rejects.
- Generate database IDs and resolve batch, route, and canonical stop
  references only after the required mappings and live schema are verified.

### Current import readiness

**CSV import is BLOCKED.** Offline source route sequences and ETA target-order
conversions passed the dry run, but live route-code IDs, physical stop
mappings, driver identities, live route-stop order, existing schedules, and
live target-table definitions have not been verified. Live schema verification,
mappings, data counts, and schedule conflict checks remain **NOT VERIFIED**.
Do not import data while these blockers remain.

## Handoff and submission status

The original GitHub database handoff was pushed to branch
`database-development` in commit `86de694`; the latest pushed documentation
update is commit `1fdc438`. These pushes do not claim that the assignment was
submitted. Offline validation is complete, while live verification and CSV
import remain pending. Import remains **BLOCKED / NOT READY** under approved
Option 2 until authoritative mappings and required approvals are available.

## Validation and safe import procedure

1. Run offline preflight first: verify encoding, headers, parsed row counts,
   blank/malformed records, duplicate route codes, types, nulls, numeric
   constraints, weekday values, and route/stop mappings. Preflight must not
   connect to MySQL.
2. Produce a dry-run report with source and target mappings, proposed inserts,
   unresolved identities, and rejected rows. Do not continue with unresolved
   route or stop identities.
3. Before any live import, separately verify the live schema and compare it
   with this target. Do not assume `CREATE TABLE IF NOT EXISTS` updates an
   existing table. The user must separately authorize any database connection
   or SQL execution.
4. For an approved route import, process routes, stops, and route-stop links
   in dependency order. For ETA, insert the batch and observations in one
   transaction.
5. Use explicit transactions and avoid `INSERT IGNORE`, `REPLACE`, or blind
   upserts. The proposed importer should default to dry-run and require an
   explicit apply action. Recommended behavior is all-or-nothing: any
   validation or relationship error prevents commit.
6. On any failure before commit, roll back the transaction and retain the
   error report. After commit, verify counts, unique source rows, foreign-key
   relationships, and the schema metadata.
7. MySQL DDL may auto-commit; schema installation is not covered by the data
   transaction. Back up and review a migration before applying schema changes.
   Do not store credentials in this folder.

After a data transaction commits, `ROLLBACK` cannot undo it. If post-commit
validation fails, use a separately reviewed compensating transaction based on
the recorded batch ID and exact inserted IDs: remove ETA observations before
their batch, and route-stop links before newly inserted stops or routes. Only
remove rows created by that import and only when no other records reference
them; otherwise restore from an approved backup or correct the data forward.
Never use broad deletes as an import rollback.

The schema has no file-hash column, so duplicate-file prevention is not
database-enforced. Import tooling must record a SHA-256 checksum in a durable
import ledger/report and abort by default if that checksum was already
imported; the unique `(batch_id, source_row_number)` key only prevents
duplicate source-row numbers within one batch. Do not treat a new batch ID as
protection against re-importing the same file.

These are recommendations, not implemented safeguards. SHA-256 file
protection, a durable hash-based re-import ledger, an importer, tested
transaction/rollback handling, and a durable rejected-row workflow are not
implemented. Documenting these requirements does not mean they are complete.
