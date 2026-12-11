-- DigitalDNS PostgreSQL Initialization Script
-- Runs on first database creation
-- Only creates extensions that require superuser privileges

-- Create extensions (cannot be created by Django migrations)
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pgcrypto";
CREATE EXTENSION IF NOT EXISTS "pg_trgm";

-- Set timezone
SET TIME ZONE 'Asia/Tehran';

-- Database comment
COMMENT ON DATABASE digitaldns IS 'DigitalDNS primary database';

-- Note: All tables, indexes, enums, and constraints are managed by Django migrations
-- Run: python manage.py migrate