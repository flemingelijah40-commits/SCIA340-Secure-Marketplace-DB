-- ============================================================================
-- 04_seed_data.sql
-- Synthetic Marketplace Seed Data (No Real PII, Credentials, or Payment Data)
-- Run as db_owner or superuser after 01_schema.sql, 02_roles_and_grants.sql, and 03_rls_policies.sql
-- ============================================================================

BEGIN;

-- 1. Synthetic Users (Bcrypt-style placeholder hashes, non-routable @example.test emails)
INSERT INTO users (user_id, email, password_hash, is_active) VALUES
    ('10000000-0000-0000-0000-000000000001', 'alice.buyer@example.test',   '$2b$12$SyntheticHashPlaceholderBuyerAlice000000000000000001', TRUE),
    ('10000000-0000-0000-0000-000000000002', 'bob.buyer@example.test',     '$2b$12$SyntheticHashPlaceholderBuyerBob00000000000000000002', TRUE),
    ('20000000-0000-0000-0000-000000000001', 'carol.seller@example.test',  '$2b$12$SyntheticHashPlaceholderSellerCarol0000000000000001', TRUE),
    ('20000000-0000-0000-0000-000000000002', 'dave.seller@example.test',   '$2b$12$SyntheticHashPlaceholderSellerDave00000000000000002', TRUE),
    ('30000000-0000-0000-0000-000000000001', 'erin.support@example.test',  '$2b$12$SyntheticHashPlaceholderSupportErin0000000000000001', TRUE),
    ('30000000-0000-0000-0000-000000000002', 'frank.support@example.test', '$2b$12$SyntheticHashPlaceholderSupportFrank000000000000002', TRUE),
    ('40000000-0000-0000-0000-000000000001', 'grace.auditor@example.test', '$2b$12$SyntheticHashPlaceholderAuditorGrace000000000000001', TRUE),
    ('50000000-0000-0000-0000-000000000001', 'henry.admin@example.test',   '$2b$12$SyntheticHashPlaceholderAdminHenry0000000000000001', TRUE)
ON CONFLICT (user_id) DO NOTHING;

-- 2. Public Marketplace Profiles
INSERT INTO profiles (user_id, display_name, bio, role_type) VALUES
    ('10000000-0000-0000-0000-000000000001', 'Alice M.',        'Home office and audio enthusiast.', 'buyer'),
    ('10000000-0000-0000-0000-000000000002', 'Bob K.',          'Collector of vintage books and mechanical keyboards.', 'buyer'),
    ('20000000-0000-0000-0000-000000000001', 'Carol TechShop',  'Refurbished networking gear and peripherals.', 'seller'),
    ('20000000-0000-0000-0000-000000000002', 'Dave Craftworks', 'Handcrafted desk accessories and leather goods.', 'seller'),
    ('30000000-0000-0000-0000-000000000001', 'Support Agent Erin',  'Marketplace Dispute Resolution Team.', 'support'),
    ('30000000-0000-0000-0000-000000000002', 'Support Agent Frank', 'Trust & Safety Escalations.', 'support'),
    ('40000000-0000-0000-0000-000000000001', 'Compliance Auditor',  'Internal Security Audit.', 'auditor'),
    ('50000000-0000-0000-0000-000000000001', 'System Admin Henry',  'Marketplace Security Operations.', 'admin')
ON CONFLICT (user_id) DO NOTHING;

-- 3. Product Categories
INSERT INTO categories (category_id, category_name) VALUES
    (1, 'Electronics & Networking'),
    (2, 'Desk & Office Accessories'),
    (3, 'Books & Media'),
    (4, 'Home & Living')
ON CONFLICT (category_id) DO NOTHING;

SELECT setval('categories_category_id_seq', (SELECT COALESCE(MAX(category_id), 1) FROM categories));

-- 4. Seller Listings (Includes active and inactive items across two sellers)
INSERT INTO listings (listing_id, seller_id, category_id, title, description, price, stock_quantity, is_active) VALUES
    ('a1000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 1, 'Managed 8-Port Gigabit Switch', 'Fanless metal chassis, tested and factory reset.', 64.99, 12, TRUE),
    ('a1000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000001', 1, 'USB-C Hardware Security Key', 'FIDO2 / WebAuthn compliant security token.', 29.50, 25, TRUE),
    ('a1000000-0000-0000-0000-000000000003', '20000000-0000-0000-0000-000000000001', 1, 'Legacy Wi-Fi 5 Router (Discontinued)', 'Draft listing hidden from public catalog.', 19.99, 0, FALSE),
    ('a2000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000002', 2, 'Walnut Mechanical Keyboard Wrist Rest', 'Solid American walnut with non-slip feet.', 38.00, 8, TRUE),
    ('a2000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000002', 2, 'Full-Grain Leather Desk Mat', '32x16 inch stitched leather desk pad.', 55.00, 5, TRUE)
ON CONFLICT (listing_id) DO NOTHING;

-- 5. Orders (Completed, Disputed, and Pending states)
INSERT INTO orders (order_id, buyer_id, status, total_amount) VALUES
    -- Order 1: Completed multi-vendor order by Alice (items from both Carol and Dave)
    ('b1000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001', 'completed', 102.99),
    -- Order 2: Disputed order by Bob (item from Carol)
    ('b1000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000002', 'disputed', 59.00),
    -- Order 3: Pending order by Alice (item from Dave)
    ('b1000000-0000-0000-0000-000000000003', '10000000-0000-0000-0000-000000000001', 'pending', 55.00)
ON CONFLICT (order_id) DO NOTHING;

-- 6. Order Items (Totals strictly match parent order total_amount)
INSERT INTO order_items (order_item_id, order_id, listing_id, seller_id, quantity, unit_price) VALUES
    ('c1000000-0000-0000-0000-000000000001', 'b1000000-0000-0000-0000-000000000001', 'a1000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 1, 64.99),
    ('c1000000-0000-0000-0000-000000000002', 'b1000000-0000-0000-0000-000000000001', 'a2000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000002', 1, 38.00),
    ('c1000000-0000-0000-0000-000000000003', 'b1000000-0000-0000-0000-000000000002', 'a1000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000001', 2, 29.50),
    ('c1000000-0000-0000-0000-000000000004', 'b1000000-0000-0000-0000-000000000003', 'a2000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000002', 1, 55.00)
ON CONFLICT (order_item_id) DO NOTHING;

-- 7. Synthetic Payment Tokens (Mock provider references only)
INSERT INTO payment_tokens (payment_id, order_id, synthetic_token, status) VALUES
    ('d1000000-0000-0000-0000-000000000001', 'b1000000-0000-0000-0000-000000000001', 'tok_synth_mockpay_99a81f01', 'captured'),
    ('d1000000-0000-0000-0000-000000000002', 'b1000000-0000-0000-0000-000000000002', 'tok_synth_mockpay_77b42e09', 'captured'),
    ('d1000000-0000-0000-0000-000000000003', 'b1000000-0000-0000-0000-000000000003', 'tok_synth_mockpay_44c19d03', 'authorized')
ON CONFLICT (payment_id) DO NOTHING;

-- 8. Participant-Only Buyer-Seller Messages
INSERT INTO messages (message_id, sender_id, recipient_id, order_id, message_body) VALUES
    ('e1000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'b1000000-0000-0000-0000-000000000001', 'Does the switch include rack-mount ears?'),
    ('e1000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001', 'b1000000-0000-0000-0000-000000000001', 'Yes, rack-mount brackets and power adapter are in the box.'),
    ('e1000000-0000-0000-0000-000000000003', '10000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000001', 'b1000000-0000-0000-0000-000000000002', 'One of the two security keys arrived with a cracked housing.')
ON CONFLICT (message_id) DO NOTHING;

-- 9. Verified Reviews (Linked strictly to completed Order 1)
INSERT INTO reviews (review_id, order_id, buyer_id, listing_id, rating, comment) VALUES
    ('f1000000-0000-0000-0000-000000000001', 'b1000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001', 'a1000000-0000-0000-0000-000000000001', 5, 'Switch works cleanly and arrived quickly.')
ON CONFLICT (review_id) DO NOTHING;

-- 10. Support Cases (Case 1 assigned to Erin; Case 2 unassigned/open for testing isolation)
INSERT INTO support_cases (case_id, order_id, reporter_id, assigned_staff_id, status, issue_description) VALUES
    ('91000000-0000-0000-0000-000000000001', 'b1000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000002', '30000000-0000-0000-0000-000000000001', 'in_review', 'Buyer reported physical damage on 1 of 2 USB-C keys.'),
    ('91000000-0000-0000-0000-000000000002', 'b1000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001', NULL, 'open', 'Requesting PDF invoice copy for completed order.')
ON CONFLICT (case_id) DO NOTHING;

-- 11. Administrative Account Actions & Audit Events (Sanitized evidence, no sensitive payloads)
INSERT INTO account_actions (action_id, target_user_id, performed_by, action_type, reason) VALUES
    ('81000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', '50000000-0000-0000-0000-000000000001', 'SELLER_VERIFICATION_APPROVED', 'Completed synthetic merchant onboarding check.')
ON CONFLICT (action_id) DO NOTHING;

INSERT INTO audit_events (db_user, app_user_id, action_type, table_name, record_id, query_text) VALUES
    ('app_user', '50000000-0000-0000-0000-000000000001', 'INSERT', 'account_actions', '81000000-0000-0000-0000-000000000001', 'INSERT INTO account_actions (target_user_id, performed_by, action_type) VALUES ($1, $2, $3)'),
    ('app_user', '10000000-0000-0000-0000-000000000002', 'INSERT', 'support_cases',   '91000000-0000-0000-0000-000000000001', 'INSERT INTO support_cases (order_id, reporter_id, status) VALUES ($1, $2, $3)'),
    ('app_user', '30000000-0000-0000-0000-000000000001', 'UPDATE', 'support_cases',   '91000000-0000-0000-0000-000000000001', 'UPDATE support_cases SET status = $1 WHERE case_id = $2');

COMMIT;