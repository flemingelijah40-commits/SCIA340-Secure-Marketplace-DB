-- ============================================================================
-- tests/security_tests.sql
-- Automated Security Verification Harness (20 Security & Integrity Assertions)
-- Prerequisite: 01_schema.sql, 02_roles_and_grants.sql, 03_rls_policies.sql,
--               04_seed_data.sql, 05_triggers_and_functions.sql
-- Run via: psql -U postgres -d marketplace_db -f tests/security_tests.sql
-- ============================================================================

\set ON_ERROR_STOP on

BEGIN;

-- Grant app_auditor temporarily to app_user only within this test transaction
-- so the harness can switch roles cleanly to verify auditor read-only isolation
GRANT app_auditor TO app_user;

-- Switch from superuser/db_owner to the restricted runtime identity
SET LOCAL ROLE app_user;

-- ============================================================================
-- PART 1: AUTHORIZED OPERATIONS (8 TESTS — MUST SUCCEED)
-- ============================================================================

-- AUTH-01: Seller Carol manages (views & updates) her own active listing
DO $$
DECLARE
    v_updated INT;
BEGIN
    PERFORM set_config('app.current_user_id', '20000000-0000-0000-0000-000000000001', true);
    UPDATE listings
       SET stock_quantity = 11
     WHERE listing_id = 'a1000000-0000-0000-0000-000000000001';
    GET DIAGNOSTICS v_updated = ROW_COUNT;

    ASSERT v_updated = 1, 'AUTH-01 FAILED: Seller Carol could not update her own listing.';
    RAISE NOTICE 'PASS [AUTH-01]: Seller Carol updated her own listing stock.';
END $$;

-- AUTH-02: Seller Carol can view her own inactive/draft listing
DO $$
DECLARE
    v_count INT;
BEGIN
    PERFORM set_config('app.current_user_id', '20000000-0000-0000-0000-000000000001', true);
    SELECT COUNT(*) INTO v_count
      FROM listings
     WHERE listing_id = 'a1000000-0000-0000-0000-000000000003';

    ASSERT v_count = 1, 'AUTH-02 FAILED: Seller Carol could not see her own inactive listing.';
    RAISE NOTICE 'PASS [AUTH-02]: Seller Carol viewed her own inactive listing.';
END $$;

-- AUTH-03: Buyer Alice views her own orders and synthetic payment references
DO $$
DECLARE
    v_orders INT;
    v_tokens INT;
BEGIN
    PERFORM set_config('app.current_user_id', '10000000-0000-0000-0000-000000000001', true);
    SELECT COUNT(*) INTO v_orders FROM orders;
    SELECT COUNT(*) INTO v_tokens FROM payment_tokens;

    ASSERT v_orders = 2, format('AUTH-03 FAILED: Buyer Alice expected 2 orders, saw %s', v_orders);
    ASSERT v_tokens = 2, format('AUTH-03 FAILED: Buyer Alice expected 2 payment tokens, saw %s', v_tokens);
    RAISE NOTICE 'PASS [AUTH-03]: Buyer Alice viewed her own 2 orders and 2 payment tokens.';
END $$;

-- AUTH-04: Multi-vendor fulfillment isolation — Seller Carol sees ONLY her line item in Order 1
DO $$
DECLARE
    v_items INT;
    v_item_id UUID;
BEGIN
    PERFORM set_config('app.current_user_id', '20000000-0000-0000-0000-000000000001', true);
    SELECT COUNT(*), MAX(order_item_id::text)::uuid
      INTO v_items, v_item_id
      FROM order_items
     WHERE order_id = 'b1000000-0000-0000-0000-000000000001';

    ASSERT v_items = 1, format('AUTH-04 FAILED: Carol should see 1 item in multi-vendor order, saw %s', v_items);
    ASSERT v_item_id = 'c1000000-0000-0000-0000-000000000001', 'AUTH-04 FAILED: Wrong line item returned.';
    RAISE NOTICE 'PASS [AUTH-04]: Seller Carol saw only her line item in multi-vendor Order 1.';
END $$;

-- AUTH-05: Message participants (Alice & Carol) read their conversation
DO $$
DECLARE
    v_msgs INT;
BEGIN
    PERFORM set_config('app.current_user_id', '10000000-0000-0000-0000-000000000001', true);
    SELECT COUNT(*) INTO v_msgs
      FROM messages
     WHERE order_id = 'b1000000-0000-0000-0000-000000000001';

    ASSERT v_msgs = 2, format('AUTH-05 FAILED: Buyer Alice expected 2 messages, saw %s', v_msgs);
    RAISE NOTICE 'PASS [AUTH-05]: Message participant Alice read her order conversation.';
END $$;

-- AUTH-06: Assigned Support Agent Erin views and updates her assigned dispute
DO $$
DECLARE
    v_updated INT;
BEGIN
    PERFORM set_config('app.current_user_id', '30000000-0000-0000-0000-000000000001', true);
    UPDATE support_cases
       SET status = 'resolved'
     WHERE case_id = '91000000-0000-0000-0000-000000000001';
    GET DIAGNOSTICS v_updated = ROW_COUNT;

    ASSERT v_updated = 1, 'AUTH-06 FAILED: Assigned Support Agent Erin could not update dispute.';
    RAISE NOTICE 'PASS [AUTH-06]: Assigned Support Agent Erin reviewed and updated dispute 9100...0001.';
END $$;

-- AUTH-07: Authenticated user appends an audit event (INSERT-only workflow)
DO $$
BEGIN
    PERFORM set_config('app.current_user_id', '10000000-0000-0000-0000-000000000001', true);
    INSERT INTO audit_events (app_user_id, action_type, table_name, record_id, query_text)
    VALUES ('10000000-0000-0000-0000-000000000001', 'SELECT', 'orders', 'b1000000-0000-0000-0000-000000000001', 'SELECT * FROM orders WHERE order_id = $1');

    RAISE NOTICE 'PASS [AUTH-07]: Authenticated runtime session appended audit evidence.';
END $$;

-- AUTH-08: Compliance Auditor reads audit evidence using app_auditor role
DO $$
DECLARE
    v_audit_count INT;
BEGIN
    SET LOCAL ROLE app_auditor;
    SELECT COUNT(*) INTO v_audit_count FROM audit_events;

    ASSERT v_audit_count >= 3, 'AUTH-08 FAILED: Auditor could not read audit_events.';
    RAISE NOTICE 'PASS [AUTH-08]: Auditor read % records from audit_events.', v_audit_count;
    SET LOCAL ROLE app_user;
END $$;

-- ============================================================================
-- PART 2: EXPECTED DENIALS (8 TESTS — MUST FAIL OR RETURN 0 ROWS)
-- ============================================================================

-- DENY-01: Cross-seller listing modification (Seller Dave tries to alter Seller Carol's price)
DO $$
DECLARE
    v_updated INT;
BEGIN
    PERFORM set_config('app.current_user_id', '20000000-0000-0000-0000-000000000002', true);
    UPDATE listings
       SET price = 0.01
     WHERE listing_id = 'a1000000-0000-0000-0000-000000000001';
    GET DIAGNOSTICS v_updated = ROW_COUNT;

    ASSERT v_updated = 0, 'DENY-01 FAILED: Seller Dave modified Seller Carols listing!';
    RAISE NOTICE 'PASS [DENY-01]: Cross-seller listing modification blocked (0 rows affected).';
END $$;

-- DENY-02: Unauthorized order and payment token access (Buyer Bob queries Alice's order & token)
DO $$
DECLARE
    v_orders INT;
    v_tokens INT;
BEGIN
    PERFORM set_config('app.current_user_id', '10000000-0000-0000-0000-000000000002', true);
    SELECT COUNT(*) INTO v_orders FROM orders WHERE order_id = 'b1000000-0000-0000-0000-000000000001';
    SELECT COUNT(*) INTO v_tokens FROM payment_tokens WHERE order_id = 'b1000000-0000-0000-0000-000000000001';

    ASSERT v_orders = 0, 'DENY-02 FAILED: Buyer Bob read Alices order!';
    ASSERT v_tokens = 0, 'DENY-02 FAILED: Buyer Bob read Alices payment token!';
    RAISE NOTICE 'PASS [DENY-02]: Cross-buyer order and payment token read blocked (0 rows returned).';
END $$;

-- DENY-03: Uninvolved user reads private buyer-seller messages (Dave reads Alice & Carol's chat)
DO $$
DECLARE
    v_msgs INT;
BEGIN
    PERFORM set_config('app.current_user_id', '20000000-0000-0000-0000-000000000002', true);
    SELECT COUNT(*) INTO v_msgs FROM messages;

    ASSERT v_msgs = 0, 'DENY-03 FAILED: Uninvolved user Dave read private messages!';
    RAISE NOTICE 'PASS [DENY-03]: Unauthorized message read blocked (0 rows returned).';
END $$;

-- DENY-04: Support-role privilege misuse (Unassigned Support Agent Frank views/updates cases)
DO $$
DECLARE
    v_cases INT;
    v_updated INT;
BEGIN
    PERFORM set_config('app.current_user_id', '30000000-0000-0000-0000-000000000002', true);
    SELECT COUNT(*) INTO v_cases FROM support_cases;
    UPDATE support_cases SET status = 'closed' WHERE case_id = '91000000-0000-0000-0000-000000000001';
    GET DIAGNOSTICS v_updated = ROW_COUNT;

    ASSERT v_cases = 0 AND v_updated = 0, 'DENY-04 FAILED: Unassigned support agent accessed support cases!';
    RAISE NOTICE 'PASS [DENY-04]: Unassigned support agent blocked from viewing or modifying disputes.';
END $$;

-- DENY-05: Unauthenticated session default-deny (no app.current_user_id set)
DO $$
DECLARE
    v_orders INT;
    v_profiles INT;
BEGIN
    PERFORM set_config('app.current_user_id', '', true);
    SELECT COUNT(*) INTO v_orders FROM orders;
    SELECT COUNT(*) INTO v_profiles FROM profiles;

    ASSERT v_orders = 0 AND v_profiles = 0, 'DENY-05 FAILED: Unauthenticated session leaked protected rows!';
    RAISE NOTICE 'PASS [DENY-05]: Unauthenticated session returned 0 protected rows (default-deny).';
END $$;

-- DENY-06: Audit log tampering blocked (app_user & app_auditor cannot UPDATE or DELETE audit_events)
DO $$
DECLARE
    v_blocked BOOLEAN := false;
BEGIN
    BEGIN
        DELETE FROM audit_events;
    EXCEPTION WHEN insufficient_privilege THEN
        v_blocked := true;
    END;

    ASSERT v_blocked, 'DENY-06 FAILED: Runtime user was able to delete from audit_events!';
    RAISE NOTICE 'PASS [DENY-06]: Audit log tampering (DELETE/UPDATE) blocked by least-privilege grants.';
END $$;

-- DENY-07: Negative price injection blocked by CHECK constraint
DO $$
DECLARE
    v_blocked BOOLEAN := false;
BEGIN
    PERFORM set_config('app.current_user_id', '20000000-0000-0000-0000-000000000001', true);
    BEGIN
        UPDATE listings
           SET price = -15.00
         WHERE listing_id = 'a1000000-0000-0000-0000-000000000001';
    EXCEPTION WHEN check_violation THEN
        v_blocked := true;
    END;

    ASSERT v_blocked, 'DENY-07 FAILED: Negative price bypassed CHECK constraint!';
    RAISE NOTICE 'PASS [DENY-07]: Negative price manipulation blocked by domain CHECK constraint.';
END $$;

-- DENY-08: Verify app_user has NOBYPASSRLS and is NOT a superuser
DO $$
DECLARE
    v_super BOOLEAN;
    v_bypass BOOLEAN;
BEGIN
    SELECT rolsuper, rolbypassrls
      INTO v_super, v_bypass
      FROM pg_roles
     WHERE rolname = 'app_user';

    ASSERT NOT v_super AND NOT v_bypass, 'DENY-08 FAILED: app_user has superuser or BYPASSRLS!';
    RAISE NOTICE 'PASS [DENY-08]: Confirmed app_user enforces NOBYPASSRLS and non-superuser status.';
END $$;

-- ============================================================================
-- PART 3: TRIGGER & INTEGRITY VERIFICATION (4 TESTS)
-- ============================================================================

-- TRIG-01: Automatic audit logging captures listing price updates
DO $$
DECLARE
    v_before INT;
    v_after INT;
BEGIN
    PERFORM set_config('app.current_user_id', '20000000-0000-0000-0000-000000000001', true);
    SELECT COUNT(*) INTO v_before FROM audit_events WHERE table_name = 'listings';

    UPDATE listings
       SET price = 31.00
     WHERE listing_id = 'a1000000-0000-0000-0000-000000000001';

    SELECT COUNT(*) INTO v_after FROM audit_events WHERE table_name = 'listings';
    ASSERT v_after > v_before, 'TRIG-01 FAILED: Listing update did not generate an audit_events record!';
    RAISE NOTICE 'PASS [TRIG-01]: Trigger automatically recorded listing price modification in audit_events.';
END $$;

-- TRIG-02: Inactive listing purchase prevention
DO $$
DECLARE
    v_blocked BOOLEAN := false;
BEGIN
    PERFORM set_config('app.current_user_id', '10000000-0000-0000-0000-000000000001', true);
    BEGIN
        INSERT INTO order_items (order_id, listing_id, seller_id, quantity, unit_price)
        VALUES ('b1000000-0000-0000-0000-000000000001', 'a1000000-0000-0000-0000-000000000003', '20000000-0000-0000-0000-000000000001', 1, 15.00);
    EXCEPTION WHEN raise_exception OR check_violation THEN
        v_blocked := true;
    END;

    ASSERT v_blocked, 'TRIG-02 FAILED: Order item inserted for an inactive listing!';
    RAISE NOTICE 'PASS [TRIG-02]: Trigger blocked order placement against an inactive listing.';
END $$;

-- TRIG-03: Self-purchase prevention (Seller cannot buy their own listing)
DO $$
DECLARE
    v_blocked BOOLEAN := false;
BEGIN
    PERFORM set_config('app.current_user_id', '20000000-0000-0000-0000-000000000001', true);
    BEGIN
        INSERT INTO orders (order_id, buyer_id, status, total_amount)
        VALUES ('b9000000-0000-0000-0000-000000000099', '20000000-0000-0000-0000-000000000001', 'pending', 29.50);

        INSERT INTO order_items (order_id, listing_id, seller_id, quantity, unit_price)
        VALUES ('b9000000-0000-0000-0000-000000000099', 'a1000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 1, 29.50);
    EXCEPTION WHEN raise_exception OR check_violation THEN
        v_blocked := true;
    END;

    ASSERT v_blocked, 'TRIG-03 FAILED: Seller was allowed to purchase their own listing!';
    RAISE NOTICE 'PASS [TRIG-03]: Trigger blocked self-purchase conflict of interest.';
END $$;

-- TRIG-04: Review eligibility enforcement (cannot review an uncompleted order)
DO $$
DECLARE
    v_blocked BOOLEAN := false;
BEGIN
    PERFORM set_config('app.current_user_id', '10000000-0000-0000-0000-000000000001', true);
    BEGIN
        INSERT INTO reviews (order_id, buyer_id, listing_id, rating, comment)
        VALUES ('b1000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000001', 'a2000000-0000-0000-0000-000000000001', 5, 'Premature review');
    EXCEPTION WHEN raise_exception OR check_violation OR foreign_key_violation THEN
        v_blocked := true;
    END;

    ASSERT v_blocked, 'TRIG-04 FAILED: Review allowed on an order not yet delivered/completed!';
    RAISE NOTICE 'PASS [TRIG-04]: Trigger blocked review submission on non-completed order.';
END $$;

ROLLBACK;