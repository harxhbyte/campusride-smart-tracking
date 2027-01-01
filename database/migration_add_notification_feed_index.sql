-- Additive MySQL 8 migration for an existing campusride_db.
-- Run only when notifications is PRESENT and the verifier reports MISSING.
-- Do not run after schema.sql has already created the index.
-- This is a one-time migration and is not rerunnable as written.
-- This changes index metadata only; it does not alter table rows.
-- DDL may take metadata locks and is not transactional.

USE campusride_db;

ALTER TABLE notifications
    ADD INDEX idx_notifications_student_feed
        (student_id, created_at, notification_id);
