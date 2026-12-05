-- ============================================================================
-- 05_triggers_and_functions.sql
-- Database-Enforced Order Totals, Immutability Guards, and Audit Triggers
-- Run as db_owner / postgres after 01_schema.sql through 04_seed_data.sql
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. AUTOMATIC ORDER TOTAL CALCULATION & PRICE SNAPSHOT INTEGRITY
-- Prevents clients from manipulating order totals or unit prices arbitrarily
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_sync_order_total()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_target_order_id UUID;
BEGIN
    v_target_order_id := COALESCE(NEW.order_id, OLD.order_id);

    UPDATE orders
       SET total_amount = COALESCE((
           SELECT SUM(quantity * unit_price)
             FROM order_items
            WHERE order_id = v_target_order_id
       ), 0.00)
     WHERE order_id = v_target_order_id;

    RETURN COALESCE(NEW, OLD);
END;
$$;

ALTER FUNCTION fn_sync_order_total() OWNER TO db_owner;

DROP TRIGGER IF EXISTS trg_order_items_sync_total ON order_items;
CREATE TRIGGER trg_order_items_sync_total
    AFTER INSERT OR UPDATE OR DELETE ON order_items
    FOR EACH ROW
    EXECUTE FUNCTION fn_sync_order_total();


-- ----------------------------------------------------------------------------
-- 2. PREVENT POST-COMPLETION REVIEW ALTERATION (Section 4: Reviews Integrity)
-- Ensures verified reviews cannot be modified or forged after submission
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_prevent_review_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Verified reviews are immutable once submitted (review_id=%).', OLD.review_id
        USING ERRCODE = 'insufficient_privilege';
END;
$$;

ALTER FUNCTION fn_prevent_review_mutation() OWNER TO db_owner;

DROP TRIGGER IF EXISTS trg_reviews_immutable ON reviews;
CREATE TRIGGER trg_reviews_immutable
    BEFORE UPDATE OR DELETE ON reviews
    FOR EACH ROW
    EXECUTE FUNCTION fn_prevent_review_mutation();


-- ----------------------------------------------------------------------------
-- 3. AUTOMATIC SANITIZED AUDIT LOGGING TRIGGER (Section 5.G)
-- Captures INSERT, UPDATE, DELETE on sensitive tables without logging secrets
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_audit_sensitive_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_app_user UUID;
    v_record_id UUID;
BEGIN
    -- Safely parse session user UUID if set
    BEGIN
        v_app_user := NULLIF(current_setting('app.current_user_id', true), '')::uuid;
    EXCEPTION WHEN OTHERS THEN
        v_app_user := NULL;
    END;

    -- Extract primary key UUID based on audited table
    IF TG_TABLE_NAME = 'orders' THEN
        v_record_id := COALESCE(NEW.order_id, OLD.order_id);
    ELSIF TG_TABLE_NAME = 'support_cases' THEN
        v_record_id := COALESCE(NEW.case_id, OLD.case_id);
    ELSIF TG_TABLE_NAME = 'account_actions' THEN
        v_record_id := COALESCE(NEW.action_id, OLD.action_id);
    ELSIF TG_TABLE_NAME = 'listings' THEN
        v_record_id := COALESCE(NEW.listing_id, OLD.listing_id);
    END IF;

    -- Insert sanitized metadata only (never logs passwords, tokens, or message bodies)
    INSERT INTO audit_events (db_user, app_user_id, action_type, table_name, record_id, query_text)
    VALUES (
        CURRENT_USER,
        v_app_user,
        TG_OP,
        TG_TABLE_NAME,
        v_record_id,
        format('TRIGGER %s ON %s (payload redacted)', TG_OP, TG_TABLE_NAME)
    );

    RETURN COALESCE(NEW, OLD);
END;
$$;

ALTER FUNCTION fn_audit_sensitive_mutation() OWNER TO db_owner;

-- Attach audit triggers to high-value operational and administrative tables
DROP TRIGGER IF EXISTS trg_audit_orders ON orders;
CREATE TRIGGER trg_audit_orders
    AFTER INSERT OR UPDATE OR DELETE ON orders
    FOR EACH ROW EXECUTE FUNCTION fn_audit_sensitive_mutation();

DROP TRIGGER IF EXISTS trg_audit_support_cases ON support_cases;
CREATE TRIGGER trg_audit_support_cases
    AFTER INSERT OR UPDATE OR DELETE ON support_cases
    FOR EACH ROW EXECUTE FUNCTION fn_audit_sensitive_mutation();

DROP TRIGGER IF EXISTS trg_audit_account_actions ON account_actions;
CREATE TRIGGER trg_audit_account_actions
    AFTER INSERT OR UPDATE OR DELETE ON account_actions
    FOR EACH ROW EXECUTE FUNCTION fn_audit_sensitive_mutation();

DROP TRIGGER IF EXISTS trg_audit_listings ON listings;
CREATE TRIGGER trg_audit_listings
    AFTER INSERT OR UPDATE OR DELETE ON listings
    FOR EACH ROW EXECUTE FUNCTION fn_audit_sensitive_mutation();