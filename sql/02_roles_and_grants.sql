-- ============================================================================
-- 02_roles_and_grants.sql
-- Role-Based Access Control (RBAC), Ownership Separation, and Privilege Grants
-- ============================================================================

-- 1. Create NOLOGIN Group Roles & LOGIN Runtime Application Account
DO $$
BEGIN
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'db_owner') THEN
        CREATE ROLE db_owner NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'app_anonymous') THEN
        CREATE ROLE app_anonymous NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'app_authenticated') THEN
        CREATE ROLE app_authenticated NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'app_auditor') THEN
        CREATE ROLE app_auditor NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'app_user') THEN
        CREATE ROLE app_user LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS PASSWORD 'ChangeThisInDevOnly_Placeholder!';
    END IF;
END $$;

-- 2. Transfer Schema, Table, and Sequence Ownership to db_owner
-- Prevents app_user from executing DDL, altering RLS policies, or bypassing RLS
ALTER SCHEMA public OWNER TO db_owner;

ALTER TABLE users OWNER TO db_owner;
ALTER TABLE profiles OWNER TO db_owner;
ALTER TABLE categories OWNER TO db_owner;
ALTER TABLE listings OWNER TO db_owner;
ALTER TABLE orders OWNER TO db_owner;
ALTER TABLE order_items OWNER TO db_owner;
ALTER TABLE payment_tokens OWNER TO db_owner;
ALTER TABLE messages OWNER TO db_owner;
ALTER TABLE reviews OWNER TO db_owner;
ALTER TABLE support_cases OWNER TO db_owner;
ALTER TABLE account_actions OWNER TO db_owner;
ALTER TABLE audit_events OWNER TO db_owner;

ALTER SEQUENCE categories_category_id_seq OWNER TO db_owner;
ALTER SEQUENCE audit_events_audit_id_seq OWNER TO db_owner;

-- 3. Revoke Default Access from PUBLIC
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM PUBLIC;
REVOKE ALL ON SCHEMA public FROM PUBLIC;

-- 4. Grant Connection and Schema Usage
-- Note: Update 'marketplace_db' if your database uses a different name
GRANT CONNECT ON DATABASE marketplace_db TO app_user;
GRANT USAGE ON SCHEMA public TO app_user;
GRANT USAGE ON SCHEMA public TO app_anonymous, app_authenticated, app_auditor;

-- Bind runtime login identity to the authenticated application group role
GRANT app_authenticated TO app_user;

-- 5. Anonymous Role Privileges (Unauthenticated Browsing)
GRANT SELECT ON categories, listings, profiles, reviews TO app_anonymous;

-- 6. Authenticated Application Role Privileges (Runtime Operations)
-- Profiles: Users manage their own public profile (enforced via RLS)
GRANT SELECT, INSERT, UPDATE ON profiles TO app_authenticated;

-- Marketplace & Fulfillment: Scoped per user via RLS policies
GRANT SELECT, INSERT, UPDATE ON listings, orders, support_cases TO app_authenticated;
GRANT SELECT, INSERT ON order_items, messages, reviews TO app_authenticated;
GRANT SELECT ON categories TO app_authenticated;

-- Payment Tokens: Synthetic provider references only (no deletes)
GRANT SELECT, INSERT, UPDATE ON payment_tokens TO app_authenticated;

-- Audit Events: Append-only logging (UPDATE and DELETE deliberately withheld)
GRANT INSERT ON audit_events TO app_authenticated;
GRANT USAGE, SELECT ON SEQUENCE audit_events_audit_id_seq TO app_authenticated;

-- 7. Auditor Role Privileges (Read-Only Security Review)
GRANT SELECT ON audit_events, account_actions, support_cases, orders, profiles TO app_auditor;

-- 8. Default Privileges for Future Objects Created by db_owner
ALTER DEFAULT PRIVILEGES FOR ROLE db_owner IN SCHEMA public
    REVOKE ALL ON TABLES FROM PUBLIC;
ALTER DEFAULT PRIVILEGES FOR ROLE db_owner IN SCHEMA public
    REVOKE ALL ON SEQUENCES FROM PUBLIC;

-- ============================================================================
-- 9. ADDITIONAL SEPARATED IDENTITIES (Section 5.B Role Separation)
-- ============================================================================
DO $$
BEGIN
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'app_admin') THEN
        CREATE ROLE app_admin NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'backup_operator') THEN
        CREATE ROLE backup_operator NOLOGIN;
    END IF;
END $$;

-- Administrative Role: Can manage categories and log account_actions,
-- but CANNOT alter schema DDL, disable RLS, or delete audit_events
GRANT USAGE ON SCHEMA public TO app_admin;
GRANT SELECT, INSERT, UPDATE ON categories TO app_admin;
GRANT USAGE, SELECT ON SEQUENCE categories_category_id_seq TO app_admin;
GRANT SELECT, INSERT ON account_actions TO app_admin;
GRANT SELECT ON users, profiles, listings, orders, support_cases TO app_admin;

-- Backup Operator Role: Read-only access across all tables and sequences for pg_dump
GRANT CONNECT ON DATABASE marketplace_db TO backup_operator;
GRANT USAGE ON SCHEMA public TO backup_operator;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO backup_operator;
GRANT SELECT ON ALL SEQUENCES IN SCHEMA public TO backup_operator;

-- Lock down function execution from PUBLIC
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA public FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fn_sync_order_total(), fn_prevent_review_mutation(), fn_audit_sensitive_mutation() TO app_authenticated, app_admin;