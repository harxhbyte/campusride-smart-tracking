-- Read-only coordinate, speed, and timestamp audit.
-- Run only after verify_schema_readonly.sql confirms stops and live_tracking
-- are present; this file references those tables directly.
-- A future timestamp is an audit finding, not a schema violation: the valid
-- clock-skew and session-time-zone policy must be agreed by the backend.

SELECT 'stops_out_of_range_coordinates' AS data_check, COUNT(*) AS finding_count
FROM stops
WHERE (latitude IS NOT NULL AND latitude NOT BETWEEN -90 AND 90)
   OR (longitude IS NOT NULL AND longitude NOT BETWEEN -180 AND 180)
UNION ALL
SELECT 'tracking_out_of_range_coordinates', COUNT(*)
FROM live_tracking
WHERE latitude NOT BETWEEN -90 AND 90
   OR longitude NOT BETWEEN -180 AND 180
UNION ALL
SELECT 'tracking_negative_speed', COUNT(*)
FROM live_tracking
WHERE speed < 0
UNION ALL
SELECT 'tracking_timestamp_in_future', COUNT(*)
FROM live_tracking
WHERE recorded_at > CURRENT_TIMESTAMP();
