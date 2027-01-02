-- Read-only data-integrity and coverage reports.
-- Run only after verify_schema_readonly.sql confirms all referenced tables.
-- Candidate duplicates and schedule gaps require review; they are not all
-- schema violations. Coordinate, speed, and future-time checks are in
-- verify_tracking_data.sql.

-- Candidate repeated daily assignments. The schema has no assignment
-- idempotency key, so identical values are flagged for review only.
SELECT bus_id, driver_id, route_id, assignment_date, status,
       COUNT(*) AS matching_assignment_rows
FROM bus_assignments
GROUP BY bus_id, driver_id, route_id, assignment_date, status
HAVING COUNT(*) > 1
ORDER BY assignment_date, bus_id, driver_id, route_id;

-- Candidate identical GPS samples. A repeated location can be legitimate;
-- this report does not determine whether an ingestion retry caused it.
-- Bind an inclusive start and exclusive end to keep the scan bounded.
SELECT trip_id, recorded_at, latitude, longitude, speed,
       COUNT(*) AS matching_tracking_rows
FROM live_tracking
WHERE recorded_at >= ?
  AND recorded_at < ?
GROUP BY trip_id, recorded_at, latitude, longitude, speed
HAVING COUNT(*) > 1
ORDER BY recorded_at DESC, trip_id;

-- Foreign-key relationships that should be guaranteed by the schema.
-- Nonzero counts may indicate legacy data or disabled FK enforcement.
SELECT 'assignment_missing_bus' AS relationship_check, COUNT(*) AS finding_count
FROM bus_assignments AS ba
LEFT JOIN buses AS b ON b.bus_id = ba.bus_id
WHERE b.bus_id IS NULL
UNION ALL
SELECT 'assignment_missing_driver', COUNT(*)
FROM bus_assignments AS ba
LEFT JOIN drivers AS d ON d.driver_id = ba.driver_id
WHERE d.driver_id IS NULL
UNION ALL
SELECT 'assignment_missing_route', COUNT(*)
FROM bus_assignments AS ba
LEFT JOIN routes AS r ON r.route_id = ba.route_id
WHERE r.route_id IS NULL
UNION ALL
SELECT 'trip_missing_assignment', COUNT(*)
FROM trips AS t
LEFT JOIN bus_assignments AS ba ON ba.assignment_id = t.assignment_id
WHERE ba.assignment_id IS NULL
UNION ALL
SELECT 'tracking_missing_trip', COUNT(*)
FROM live_tracking AS lt
LEFT JOIN trips AS t ON t.trip_id = lt.trip_id
WHERE t.trip_id IS NULL
UNION ALL
SELECT 'route_stop_missing_route', COUNT(*)
FROM route_stops AS rs
LEFT JOIN routes AS r ON r.route_id = rs.route_id
WHERE r.route_id IS NULL
UNION ALL
SELECT 'route_stop_missing_stop', COUNT(*)
FROM route_stops AS rs
LEFT JOIN stops AS s ON s.stop_id = rs.stop_id
WHERE s.stop_id IS NULL
UNION ALL
SELECT 'schedule_missing_route_stop', COUNT(*)
FROM route_stop_schedules AS rss
LEFT JOIN route_stops AS rs
       ON rs.route_id = rss.route_id
      AND rs.stop_id = rss.stop_id
WHERE rs.route_id IS NULL
UNION ALL
SELECT 'preference_missing_student', COUNT(*)
FROM student_transit_preferences AS stp
LEFT JOIN students AS s ON s.student_id = stp.student_id
WHERE s.student_id IS NULL
UNION ALL
SELECT 'preference_incomplete_route_stop_pair', COUNT(*)
FROM student_transit_preferences AS stp
WHERE (stp.preferred_route_id IS NULL)
   <> (stp.boarding_stop_id IS NULL)
UNION ALL
SELECT 'preference_missing_route_stop', COUNT(*)
FROM student_transit_preferences AS stp
LEFT JOIN route_stops AS rs
       ON rs.route_id = stp.preferred_route_id
      AND rs.stop_id = stp.boarding_stop_id
WHERE stp.preferred_route_id IS NOT NULL
  AND stp.boarding_stop_id IS NOT NULL
  AND rs.route_id IS NULL
UNION ALL
SELECT 'notification_missing_student', COUNT(*)
FROM notifications AS n
LEFT JOIN students AS s ON s.student_id = n.student_id
WHERE n.student_id IS NOT NULL
  AND s.student_id IS NULL
UNION ALL
SELECT 'notification_missing_admin', COUNT(*)
FROM notifications AS n
LEFT JOIN admins AS a ON a.admin_id = n.admin_id
WHERE n.admin_id IS NOT NULL
  AND a.admin_id IS NULL
UNION ALL
SELECT 'eta_observation_missing_batch', COUNT(*)
FROM eta_training_observations AS o
LEFT JOIN eta_import_batches AS b ON b.batch_id = o.batch_id
WHERE b.batch_id IS NULL
UNION ALL
SELECT 'eta_observation_missing_route', COUNT(*)
FROM eta_training_observations AS o
LEFT JOIN routes AS r ON r.route_id = o.route_id
WHERE r.route_id IS NULL
UNION ALL
SELECT 'eta_observation_missing_route_stop', COUNT(*)
FROM eta_training_observations AS o
LEFT JOIN route_stops AS rs
       ON rs.route_id = o.route_id
      AND rs.stop_order = o.target_stop_order_canonical
WHERE rs.route_id IS NULL;

-- These entities have no assignment row of any status; this does not assert
-- whether a historical assignment is currently operational.
SELECT 'bus_without_assignment_history' AS entity_type,
       b.bus_id AS entity_id, b.bus_number AS entity_label
FROM buses AS b
WHERE NOT EXISTS (
    SELECT 1
    FROM bus_assignments AS ba
    WHERE ba.bus_id = b.bus_id
)
UNION ALL
SELECT 'driver_without_assignment_history',
       d.driver_id, d.full_name
FROM drivers AS d
WHERE NOT EXISTS (
    SELECT 1
    FROM bus_assignments AS ba
    WHERE ba.driver_id = d.driver_id
)
ORDER BY entity_type, entity_id;

-- Report route stops missing either schedule kind. The schema does not
-- require both kinds for every stop; treat these rows as coverage gaps.
SELECT r.route_id, r.route_code, rs.stop_id, s.stop_name, rs.stop_order,
       MAX(CASE WHEN rss.schedule_kind = 'MorningPickup' THEN 1 ELSE 0 END)
           AS has_morning_pickup,
       MAX(CASE WHEN rss.schedule_kind = 'EveningDropoff' THEN 1 ELSE 0 END)
           AS has_evening_dropoff
FROM route_stops AS rs
JOIN routes AS r ON r.route_id = rs.route_id
JOIN stops AS s ON s.stop_id = rs.stop_id
LEFT JOIN route_stop_schedules AS rss
       ON rss.route_id = rs.route_id
      AND rss.stop_id = rs.stop_id
GROUP BY r.route_id, r.route_code, rs.stop_id, s.stop_name, rs.stop_order
HAVING MAX(CASE WHEN rss.schedule_kind = 'MorningPickup' THEN 1 ELSE 0 END) = 0
    OR MAX(CASE WHEN rss.schedule_kind = 'EveningDropoff' THEN 1 ELSE 0 END) = 0
ORDER BY r.route_code, rs.stop_order;
