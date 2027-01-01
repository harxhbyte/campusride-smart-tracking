[1mdiff --git a/database/FINAL_HANDOFF.md b/database/FINAL_HANDOFF.md[m
[1mindex 8c6c46b..84c8596 100644[m
[1m--- a/database/FINAL_HANDOFF.md[m
[1m+++ b/database/FINAL_HANDOFF.md[m
[36m@@ -61,10 +61,11 @@[m [mserver version and existing live data/constraints remain **NOT VERIFIED**.[m
   has not defined a logical ETA key, so logical duplicates remain **NOT[m
   VERIFIED**.[m
 - Read-only verification files are prepared:[m
[31m-  - [`verify_schema_readonly.sql`](./verify_schema_readonly.sql): eight[m
[32m+[m[32m  - [`verify_schema_readonly.sql`](./verify_schema_readonly.sql): nine[m
     read-only SELECT result sets covering MySQL version, schema[m
     presence/defaults, tables/engines, columns, keys/foreign keys, indexes,[m
[31m-    CHECK constraints, and character sets and collations.[m
[32m+[m[32m    the required notification-feed index, CHECK constraints, and character[m
[32m+[m[32m    sets and collations.[m
   - [`verify_import_readiness.sql`](./verify_import_readiness.sql): five[m
     result sets for routes, stops, drivers, route stops, and schedules.[m
   - [`verify_routes.sql`](./verify_routes.sql),[m
[36m@@ -78,6 +79,12 @@[m [mserver version and existing live data/constraints remain **NOT VERIFIED**.[m
   tracking timestamps are explicitly non-null; and parent-before-child[m
   creation order is documented. This is a source review, not proof that the[m
   live database matches.[m
[32m+[m[32m- The target schema includes[m
[32m+[m[32m  `idx_notifications_student_feed (student_id, created_at, notification_id)`[m
[32m+[m[32m  for the documented student notification-history query. An additive[m
[32m+[m[32m  one-time migration is provided for existing installations where the[m
[32m+[m[32m  read-only verifier confirms that no equivalent leading-column index exists.[m
[32m+[m[32m  Neither the migration nor any live DDL has been executed.[m
 - A fresh schema install now explicitly requests `utf8mb4`. The server's[m
   default collation is intentionally not hard-coded; review the deployed[m
   collation and existing schema defaults with the read-only verifier.[m
[36m@@ -117,9 +124,9 @@[m [mthe available evidence.[m
 ## Database package verification status[m
 [m
 - **DONE (static design review):** 15 target tables, key relationships,[m
[31m-  compatible FK types, declared uniqueness/indexes, engine choices, charset[m
[31m-  behavior, and MySQL CHECK-constraint requirement have been reviewed in the[m
[31m-  SQL source and documented.[m
[32m+[m[32m  compatible FK types, declared uniqueness/indexes (including the notification[m
[32m+[m[32m  feed index), engine choices, charset behavior, and MySQL CHECK-constraint[m
[32m+[m[32m  requirement have been reviewed in the SQL source and documented.[m
 - **DONE (package prepared):** fresh-install command, privilege guidance,[m
   placeholder connection settings, SQLTools instructions, backend query[m
   examples, tracking/ETA boundaries, and an isolated transactional CRUD test[m
[1mdiff --git a/database/README.md b/database/README.md[m
[1mindex 638d25b..87a24f8 100644[m
[1m--- a/database/README.md[m
[1m+++ b/database/README.md[m
[36m@@ -8,7 +8,9 @@[m [mverification, and database-only import documentation and tooling.[m
 - `schema.sql` documents the target database structure.[m
 - `verify_schema_readonly.sql` reports the MySQL server version and live[m
   metadata for tables, columns, constraints, indexes, and CHECK constraints.[m
[31m-  It does not assert that the reported schema matches this design.[m
[32m+[m[32m  It also reports whether the notification-feed index is present. Other[m
[32m+[m[32m  metadata result sets are informational and do not assert that the full[m
[32m+[m[32m  reported schema matches this design.[m
 - `verify_import_readiness.sql` contains five read-only source-to-database[m
   mapping checks. `verify_routes.sql`, `verify_stops.sql`,[m
   `verify_drivers.sql`, `verify_route_stops.sql`, and `verify_schedules.sql`[m
[36m@@ -37,6 +39,14 @@[m [mverification, and database-only import documentation and tooling.[m
   parent-before-child order. Apply it only to a new, empty database on the[m
   intended local/development MySQL instance. `CREATE TABLE IF NOT EXISTS`[m
   does not migrate or reconcile existing definitions.[m
[32m+[m[32m- For an existing installation, first run `verify_schema_readonly.sql`.[m
[32m+[m[32m  Confirm `notifications` is `PRESENT`; if the student-feed index check[m
[32m+[m[32m  reports `MISSING`, review and apply[m
[32m+[m[32m  [`migration_add_notification_feed_index.sql`](./migration_add_notification_feed_index.sql)[m
[32m+[m[32m  once in the intended environment. The script is not rerunnable. It adds an[m
[32m+[m[32m  index only and does not change rows; as with other MySQL DDL, it may take[m
[32m+[m[32m  metadata locks and auto-commits. Do not run it when the equivalent index is[m
[32m+[m[32m  already present.[m
 [m
 For SQLTools, create/select a connection to the intended **local disposable**[m
 MySQL server, with database `campusride_db`, host `127.0.0.1`, port `3306`,[m
[36m@@ -178,7 +188,7 @@[m [mdefault. `AUTO_INCREMENT` columns are primary keys unless otherwise noted.[m
 | `bus_assignments` | `assignment_id INT AUTO_INCREMENT`; `bus_id INT NOT NULL`; `driver_id INT NOT NULL`; `route_id INT NOT NULL`; `assignment_date DATE NOT NULL`; `status VARCHAR(30) NULL DEFAULT 'Active'` | PK `assignment_id`; FKs to `buses`, `drivers`, `routes` | No declared unique key. InnoDB supplies indexes needed by the foreign keys where absent. |[m
 | `trips` | `trip_id INT AUTO_INCREMENT`; `assignment_id INT NOT NULL`; `start_time DATETIME NULL`; `end_time DATETIME NULL`; `trip_status VARCHAR(30) NULL DEFAULT 'Scheduled'` | PK `trip_id`; FK to `bus_assignments(assignment_id)` | No declared unique key; FK-supporting index |[m
 | `live_tracking` | `tracking_id BIGINT AUTO_INCREMENT`; `trip_id INT NOT NULL`; `latitude DECIMAL(10,7) NOT NULL`; `longitude DECIMAL(10,7) NOT NULL`; `speed DECIMAL(6,2) NULL`; `recorded_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP` | PK `tracking_id`; FK to `trips(trip_id)` | `idx_tracking_trip_time (trip_id, recorded_at)` |[m
[31m-| `notifications` | `notification_id INT AUTO_INCREMENT`; `student_id INT NULL`; `admin_id INT NULL`; `title VARCHAR(150) NOT NULL`; `message TEXT NOT NULL`; `notification_type VARCHAR(50) NULL`; `created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP`; `read_at DATETIME NULL` | PK `notification_id`; optional FKs to `students(student_id)` and `admins(admin_id)` | No declared unique key; FK-supporting indexes |[m
[32m+[m[32m| `notifications` | `notification_id INT AUTO_INCREMENT`; `student_id INT NULL`; `admin_id INT NULL`; `title VARCHAR(150) NOT NULL`; `message TEXT NOT NULL`; `notification_type VARCHAR(50) NULL`; `created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP`; `read_at DATETIME NULL` | PK `notification_id`; optional FKs to `students(student_id)` and `admins(admin_id)` | `idx_notifications_student_feed (student_id, created_at, notification_id)`; FK-supporting indexes |[m
 [m
 All FK column and referenced column types in the schema match, including[m
 integer signedness and composite-key order. Referenced columns are primary or[m
[36m@@ -280,6 +290,11 @@[m [mExact vocabularies and tighter numeric bounds are not defined here.[m
 - `eta_training_observations`: unique key `(batch_id, source_row_number)`;[m
   approved index `(route_id, shift, day_of_week)`; explicitly named supporting[m
   index `(route_id, target_stop_order_canonical)` for its composite FK.[m
[32m+[m[32m- `notifications`: `idx_notifications_student_feed[m
[32m+[m[32m  (student_id, created_at, notification_id)` supports the documented[m
[32m+[m[32m  student-specific notification history query, including its newest-first[m
[32m+[m[32m  ordering and stable ID tie-breaker. The leading `student_id` also supports[m
[32m+[m[32m  that foreign key.[m
 [m
 The ETA unique key also supports the `batch_id` FK, and the approved[m
 route/shift/day index supports the single-column `route_id` FK. The[m
[36m@@ -287,6 +302,13 @@[m [mroute/stop-order composite FK needs its own supporting index. Parent references[m
 are supported by `route_stops` primary key `(route_id, stop_id)` and unique key[m
 `(route_id, stop_order)`.[m
 [m
[32m+[m[32m`schema.sql` creates the notification feed index on fresh installs. Existing[m
[32m+[m[32minstallations need the separately reviewed, additive[m
[32m+[m[32m`migration_add_notification_feed_index.sql` only if the read-only verifier[m
[32m+[m[32mfinds no index with those leading columns; `CREATE TABLE IF NOT EXISTS` does[m
[32m+[m[32mnot add it to an existing table. No other index was added because the[m
[32m+[m[32mdocumented query patterns do not establish a further access-path requirement.[m
[32m+[m
 ### Route-stop order constraint status[m
 [m
 The target `schema.sql` defines `CHECK (stop_order >= 1)` because route-stop[m
[1mdiff --git a/database/migration_add_notification_feed_index.sql b/database/migration_add_notification_feed_index.sql[m
[1mnew file mode 100644[m
[1mindex 0000000..66e2bc7[m
[1m--- /dev/null[m
[1m+++ b/database/migration_add_notification_feed_index.sql[m
[36m@@ -0,0 +1,12 @@[m
[32m+[m[32m-- Additive MySQL 8 migration for an existing campusride_db.[m
[32m+[m[32m-- Run only when notifications is PRESENT and the verifier reports MISSING.[m
[32m+[m[32m-- Do not run after schema.sql has already created the index.[m
[32m+[m[32m-- This is a one-time migration and is not rerunnable as written.[m
[32m+[m[32m-- This changes index metadata only; it does not alter table rows.[m
[32m+[m[32m-- DDL may take metadata locks and is not transactional.[m
[32m+[m
[32m+[m[32mUSE campusride_db;[m
[32m+[m
[32m+[m[32mALTER TABLE notifications[m
[32m+[m[32m    ADD INDEX idx_notifications_student_feed[m
[32m+[m[32m        (student_id, created_at, notification_id);[m
[1mdiff --git a/database/schema.sql b/database/schema.sql[m
[1mindex 50a8cda..c9e304f 100644[m
[1m--- a/database/schema.sql[m
[1m+++ b/database/schema.sql[m
[36m@@ -131,6 +131,8 @@[m [mCREATE TABLE IF NOT EXISTS notifications ([m
     notification_type VARCHAR(50),[m
     created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,[m
     read_at DATETIME,[m
[32m+[m[32m    INDEX idx_notifications_student_feed[m
[32m+[m[32m        (student_id, created_at, notification_id),[m
     FOREIGN KEY (student_id) REFERENCES students(student_id),[m
     FOREIGN KEY (admin_id) REFERENCES admins(admin_id)[m
 ) ENGINE=InnoDB;[m
[36m@@ -259,3 +261,4 @@[m [mCREATE TABLE IF NOT EXISTS eta_training_observations ([m
 [m
 -- CHECK ALL TABLES[m
 SHOW TABLES;[m
[41m+[m
[1mdiff --git a/database/verify_schema_readonly.sql b/database/verify_schema_readonly.sql[m
[1mindex 2181674..e8e0326 100644[m
[1m--- a/database/verify_schema_readonly.sql[m
[1m+++ b/database/verify_schema_readonly.sql[m
[36m@@ -120,6 +120,27 @@[m [mWHERE s.table_schema = 'campusride_db'[m
   )[m
 ORDER BY s.table_name, s.index_name, s.seq_in_index;[m
 [m
[32m+[m[32m-- 4a. Required leading index columns for the documented student feed query[m
[32m+[m[32mSELECT 'notifications(student_id, created_at, notification_id)' AS expected_index,[m
[32m+[m[32m       CASE[m
[32m+[m[32m           WHEN EXISTS ([m
[32m+[m[32m               SELECT 1[m
[32m+[m[32m               FROM information_schema.statistics AS s[m
[32m+[m[32m               WHERE s.table_schema = 'campusride_db'[m
[32m+[m[32m                 AND s.table_name = 'notifications'[m
[32m+[m[32m                 AND s.non_unique = 1[m
[32m+[m[32m               GROUP BY s.index_name[m
[32m+[m[32m               HAVING COUNT(*) >= 3[m
[32m+[m[32m                  AND MAX(CASE WHEN s.seq_in_index = 1 THEN s.column_name END)[m
[32m+[m[32m                      = 'student_id'[m
[32m+[m[32m                  AND MAX(CASE WHEN s.seq_in_index = 2 THEN s.column_name END)[m
[32m+[m[32m                      = 'created_at'[m
[32m+[m[32m                  AND MAX(CASE WHEN s.seq_in_index = 3 THEN s.column_name END)[m
[32m+[m[32m                      = 'notification_id'[m
[32m+[m[32m           ) THEN 'PRESENT'[m
[32m+[m[32m           ELSE 'MISSING'[m
[32m+[m[32m       END AS index_status;[m
[32m+[m
 -- 5. Check constraints[m
 SELECT tc.table_name,[m
        cc.constraint_name,[m
