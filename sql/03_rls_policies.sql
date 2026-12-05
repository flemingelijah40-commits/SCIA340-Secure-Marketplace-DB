-- Enable RLS across sensitive operational tables
ALTER TABLE listings ENABLE ROW LEVEL SECURITY;
ALTER TABLE orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE support_cases ENABLE ROW LEVEL SECURITY;

-- Dynamic Session Context Helper:
-- Set in application connection pool before running queries:
-- SET LOCAL app.current_user_id = 'user-uuid-here';

----------------------------------------------------
-- LISTINGS POLICIES
----------------------------------------------------
-- Anyone can view active listings
CREATE POLICY p_listings_select ON listings
    FOR SELECT USING (is_active = TRUE OR seller_id = NULLIF(current_setting('app.current_user_id', true), '')::uuid);

-- Sellers can only insert/update their own listings
CREATE POLICY p_listings_insert ON listings
    FOR INSERT WITH CHECK (seller_id = NULLIF(current_setting('app.current_user_id', true), '')::uuid);

CREATE POLICY p_listings_update ON listings
    FOR UPDATE USING (seller_id = NULLIF(current_setting('app.current_user_id', true), '')::uuid);

----------------------------------------------------
-- ORDERS POLICIES
----------------------------------------------------
-- Helper function to check seller ownership on an order without triggering RLS recursion
CREATE OR REPLACE FUNCTION public.is_order_seller(target_order_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER

SET search_path = public, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.order_items
        WHERE order_id = target_order_id
          AND seller_id = NULLIF(current_setting('app.current_user_id', true), '')::UUID
    );
$$;

REVOKE ALL ON FUNCTION public.is_order_seller(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_order_seller(UUID) TO app_authenticated, app_admin;

-- Buyers can see their orders; Sellers can see orders containing their products
DROP POLICY IF EXISTS p_orders_select ON orders;
CREATE POLICY p_orders_select ON orders
    FOR SELECT USING (
        buyer_id = NULLIF(current_setting('app.current_user_id', true), '')::UUID
        OR public.is_order_seller(order_id)
    );

----------------------------------------------------
-- MESSAGES POLICIES
----------------------------------------------------
-- Restricted strictly to sender or recipient
CREATE POLICY p_messages_select ON messages
    FOR SELECT USING (
        sender_id = NULLIF(current_setting('app.current_user_id', true), '')::uuid
        OR recipient_id = NULLIF(current_setting('app.current_user_id', true), '')::uuid
    );

----------------------------------------------------
-- REVIEWS POLICIES
----------------------------------------------------
-- Prevent review creation unless a completed order exists for the buyer
CREATE POLICY p_reviews_insert ON reviews
    FOR INSERT WITH CHECK (
        buyer_id = NULLIF(current_setting('app.current_user_id', true), '')::uuid
        AND EXISTS (
            SELECT 1 FROM orders 
            WHERE orders.order_id = reviews.order_id 
            AND orders.buyer_id = reviews.buyer_id 
            AND orders.status = 'completed'
        )
    );

-- Enable RLS on the remaining user-scoped tables
ALTER TABLE support_cases ENABLE ROW LEVEL SECURITY;
ALTER TABLE order_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE profiles ENABLE ROW LEVEL SECURITY;

----------------------------------------------------
-- SUPPORT CASES POLICIES
----------------------------------------------------
-- Reporters see cases they filed; Support staff see ONLY cases assigned to them
CREATE POLICY p_support_cases_select ON support_cases
    FOR SELECT USING (
        reporter_id = NULLIF(current_setting('app.current_user_id', true), '')::uuid
        OR assigned_staff_id = NULLIF(current_setting('app.current_user_id', true), '')::uuid
    );

-- Any authenticated user can file a support case for their own order
CREATE POLICY p_support_cases_insert ON support_cases
    FOR INSERT WITH CHECK (
        reporter_id = NULLIF(current_setting('app.current_user_id', true), '')::uuid
        AND EXISTS (
            SELECT 1 FROM orders
            WHERE orders.order_id = support_cases.order_id
            AND orders.buyer_id = reporter_id
        )
    );

-- Only assigned support staff can update case status or details
CREATE POLICY p_support_cases_update ON support_cases
    FOR UPDATE USING (
        assigned_staff_id = NULLIF(current_setting('app.current_user_id', true), '')::uuid
    )
    WITH CHECK (
        assigned_staff_id = NULLIF(current_setting('app.current_user_id', true), '')::uuid
    );

----------------------------------------------------
-- ORDER ITEMS POLICIES
----------------------------------------------------
-- Sellers see line items for their products; Buyers see items belonging to their orders
CREATE POLICY p_order_items_select ON order_items
    FOR SELECT USING (
        seller_id = NULLIF(current_setting('app.current_user_id', true), '')::uuid
        OR EXISTS (
            SELECT 1 FROM orders
            WHERE orders.order_id = order_items.order_id
            AND orders.buyer_id = NULLIF(current_setting('app.current_user_id', true), '')::uuid
        )
    );

-- Buyers can insert order items only into orders they own
CREATE POLICY p_order_items_insert ON order_items
    FOR INSERT WITH CHECK (
        EXISTS (
            SELECT 1 FROM orders
            WHERE orders.order_id = order_items.order_id
            AND orders.buyer_id = NULLIF(current_setting('app.current_user_id', true), '')::uuid
        )
    );

----------------------------------------------------
-- PROFILES POLICIES
----------------------------------------------------
-- Public marketplace profile fields are readable by anyone
CREATE POLICY p_profiles_select ON profiles
    FOR SELECT USING (TRUE);

-- Users can create only their own profile record
CREATE POLICY p_profiles_insert ON profiles
    FOR INSERT WITH CHECK (
        user_id = NULLIF(current_setting('app.current_user_id', true), '')::uuid
    );

-- Users can modify only their own profile details
CREATE POLICY p_profiles_update ON profiles
    FOR UPDATE USING (
        user_id = NULLIF(current_setting('app.current_user_id', true), '')::uuid
    )
    WITH CHECK (
        user_id = NULLIF(current_setting('app.current_user_id', true), '')::uuid
    );
    
-- Enable RLS on payment_tokens
ALTER TABLE payment_tokens ENABLE ROW LEVEL SECURITY;

----------------------------------------------------
-- PAYMENT TOKENS POLICIES
----------------------------------------------------
-- Buyers can view synthetic payment references only for their own orders
CREATE POLICY p_payment_tokens_select ON payment_tokens
    FOR SELECT USING (
        EXISTS (
            SELECT 1 FROM orders
            WHERE orders.order_id = payment_tokens.order_id
            AND orders.buyer_id = NULLIF(current_setting('app.current_user_id', true), '')::uuid
        )
    );

-- Buyers can attach a payment reference only to an order they own
CREATE POLICY p_payment_tokens_insert ON payment_tokens
    FOR INSERT WITH CHECK (
        EXISTS (
            SELECT 1 FROM orders
            WHERE orders.order_id = payment_tokens.order_id
            AND orders.buyer_id = NULLIF(current_setting('app.current_user_id', true), '')::uuid
        )
    );

-- Payment status transitions (e.g., authorized -> captured) apply only to the buyer's order
-- WITH CHECK prevents reassigning an existing payment token to another user's order_id
CREATE POLICY p_payment_tokens_update ON payment_tokens
    FOR UPDATE USING (
        EXISTS (
            SELECT 1 FROM orders
            WHERE orders.order_id = payment_tokens.order_id
            AND orders.buyer_id = NULLIF(current_setting('app.current_user_id', true), '')::uuid
        )
    )
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM orders
            WHERE orders.order_id = payment_tokens.order_id
            AND orders.buyer_id = NULLIF(current_setting('app.current_user_id', true), '')::uuid
        )
    );
-- Enforce RLS even for table owners across all user-scoped tables
ALTER TABLE public.listings FORCE ROW LEVEL SECURITY;
ALTER TABLE public.messages FORCE ROW LEVEL SECURITY;
ALTER TABLE public.order_items FORCE ROW LEVEL SECURITY;
ALTER TABLE public.orders FORCE ROW LEVEL SECURITY;
ALTER TABLE public.payment_tokens FORCE ROW LEVEL SECURITY;
ALTER TABLE public.profiles FORCE ROW LEVEL SECURITY;
ALTER TABLE public.reviews FORCE ROW LEVEL SECURITY;
ALTER TABLE public.support_cases FORCE ROW LEVEL SECURITY;

-- Enforce RLS even for table owners across all user-scoped tables
ALTER TABLE public.listings FORCE ROW LEVEL SECURITY;
ALTER TABLE public.messages FORCE ROW LEVEL SECURITY;
ALTER TABLE public.order_items FORCE ROW LEVEL SECURITY;
ALTER TABLE public.orders FORCE ROW LEVEL SECURITY;
ALTER TABLE public.payment_tokens FORCE ROW LEVEL SECURITY;
ALTER TABLE public.profiles FORCE ROW LEVEL SECURITY;
ALTER TABLE public.reviews FORCE ROW LEVEL SECURITY;
ALTER TABLE public.support_cases FORCE ROW LEVEL SECURITY;
