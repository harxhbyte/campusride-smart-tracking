-- Additive MySQL 8.0.16+ migration for an existing campusride_db.
-- Before running:
--   * Verify all four checks are MISSING in verify_schema_readonly.sql.
--   * Run the coordinate preflight queries documented in README.md; both
--     invalid-row counts must be zero.
-- Do not run against a schema with any of these checks already present.
-- This migration adds constraints only and does not change table rows.
-- DDL auto-commits; this one-time migration is not rerunnable as written.

USE campusride_db;

ALTER TABLE stops
    ADD CONSTRAINT chk_stops_latitude_range
        CHECK (latitude IS NULL OR latitude BETWEEN -90 AND 90),
    ADD CONSTRAINT chk_stops_longitude_range
        CHECK (longitude IS NULL OR longitude BETWEEN -180 AND 180);

ALTER TABLE live_tracking
    ADD CONSTRAINT chk_live_tracking_latitude_range
        CHECK (latitude BETWEEN -90 AND 90),
    ADD CONSTRAINT chk_live_tracking_longitude_range
        CHECK (longitude BETWEEN -180 AND 180);
