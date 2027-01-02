-- Read-only live tracking query reference for CampusRide.
-- Bind parameters through the application driver; do not interpolate values.
-- Prepare each SELECT independently; parameter positions restart per query.
-- Assignment/trip statuses are nullable and unconstrained; bind non-NULL
-- backend-agreed values. Query 1 binds assignment status, then trip status.
-- Before Query 3, run Query 2 and bind stale_after_seconds twice; proceed only
-- when it returns VALID. Query 3 binds assignment status, trip status, then
-- the same positive integer stale_after_seconds value.

-- Latest available location for each bus with an active trip.
-- The per-trip lookup uses idx_tracking_trip_time; the final rank resolves
-- buses that have multiple active assignments or trips to their newest point.
-- Buses without any point are reported by Query 3 instead.
WITH active_trips AS (
    SELECT ba.bus_id, ba.assignment_id, ba.driver_id, ba.route_id, t.trip_id
    FROM bus_assignments AS ba
    JOIN trips AS t ON t.assignment_id = ba.assignment_id
    WHERE ba.status = ?
      AND t.trip_status = ?
), latest_per_trip AS (
    SELECT at.bus_id, at.assignment_id, at.driver_id, at.route_id, at.trip_id,
           latest_location.tracking_id, latest_location.latitude,
           latest_location.longitude, latest_location.speed,
           latest_location.recorded_at
    FROM active_trips AS at
    JOIN LATERAL (
        SELECT lt.tracking_id, lt.latitude, lt.longitude, lt.speed, lt.recorded_at
        FROM live_tracking AS lt
        WHERE lt.trip_id = at.trip_id
        ORDER BY lt.recorded_at DESC, lt.tracking_id DESC
        LIMIT 1
    ) AS latest_location ON TRUE
), ranked_bus_locations AS (
    SELECT lpt.*,
           ROW_NUMBER() OVER (
               PARTITION BY lpt.bus_id
               ORDER BY lpt.recorded_at DESC, lpt.tracking_id DESC
           ) AS location_rank
    FROM latest_per_trip AS lpt
)
SELECT b.bus_id, b.bus_number, d.driver_id, d.full_name AS driver_name,
       r.route_id, r.route_code, r.route_name,
       rbl.assignment_id, rbl.trip_id, rbl.tracking_id,
       rbl.latitude, rbl.longitude, rbl.speed, rbl.recorded_at
FROM ranked_bus_locations AS rbl
JOIN buses AS b ON b.bus_id = rbl.bus_id
JOIN drivers AS d ON d.driver_id = rbl.driver_id
JOIN routes AS r ON r.route_id = rbl.route_id
WHERE rbl.location_rank = 1
ORDER BY b.bus_number;

-- Query 2: validate stale_after_seconds before running the stale report.
-- A standalone SELECT cannot raise a controlled parameter error; the backend
-- must reject INVALID and not execute Query 3.
SELECT CASE
           WHEN ? > 0 AND MOD(?, 1) = 0 THEN 'VALID'
           ELSE 'INVALID'
       END AS stale_after_seconds_validation;

-- Query 3: active-trip buses with no GPS point or whose latest point exceeds
-- the validated positive stale_after_seconds threshold.
-- The status is bus-level, using the newest point across its active trips.
WITH active_trips AS (
    SELECT ba.bus_id, t.trip_id
    FROM bus_assignments AS ba
    JOIN trips AS t ON t.assignment_id = ba.assignment_id
    WHERE ba.status = ?
      AND t.trip_status = ?
), latest_per_trip AS (
    SELECT at.bus_id, latest_location.recorded_at
    FROM active_trips AS at
    LEFT JOIN LATERAL (
        SELECT lt.recorded_at
        FROM live_tracking AS lt
        WHERE lt.trip_id = at.trip_id
        ORDER BY lt.recorded_at DESC, lt.tracking_id DESC
        LIMIT 1
    ) AS latest_location ON TRUE
), latest_per_bus AS (
    SELECT bus_id, MAX(recorded_at) AS last_seen_at
    FROM latest_per_trip
    GROUP BY bus_id
)
SELECT b.bus_id, b.bus_number, lpb.last_seen_at,
       CASE
           WHEN lpb.last_seen_at IS NULL THEN 'NO_TRACKING'
           ELSE 'STALE'
       END AS tracking_status
FROM latest_per_bus AS lpb
JOIN buses AS b ON b.bus_id = lpb.bus_id
WHERE lpb.last_seen_at IS NULL
   OR lpb.last_seen_at < TIMESTAMPADD(
       SECOND, 0 - ?, CURRENT_TIMESTAMP()
   )
ORDER BY lpb.last_seen_at, b.bus_number;
