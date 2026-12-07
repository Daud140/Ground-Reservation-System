-- =============================================================================
-- Migration 00002: Row Level Security (RLS) Policies
-- GroundZero (Ground Reservation System)
-- =============================================================================

-- Enable RLS on every application table
ALTER TABLE public.profiles      ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.grounds       ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ground_images ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.bookings      ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reviews       ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.favorites     ENABLE ROW LEVEL SECURITY;

-- =============================================================================
-- 1. PROFILES POLICIES
-- =============================================================================

-- Users can view their own profile; owners/customers can view basic profile info for bookings/reviews
CREATE POLICY "profiles_select_authenticated"
    ON public.profiles FOR SELECT
    TO authenticated
    USING (true);

-- Users can insert only their own profile (normally handled by handle_new_user trigger)
CREATE POLICY "profiles_insert_own"
    ON public.profiles FOR INSERT
    TO authenticated
    WITH CHECK (auth.uid() = id);

-- Users can update only their own profile (role changes are blocked by trg_prevent_role_escalation)
CREATE POLICY "profiles_update_own"
    ON public.profiles FOR UPDATE
    TO authenticated
    USING (auth.uid() = id)
    WITH CHECK (auth.uid() = id);

-- =============================================================================
-- 2. GROUNDS POLICIES
-- =============================================================================

-- Public and authenticated users can view active grounds; owners can also view their own inactive grounds
CREATE POLICY "grounds_select_public_or_owner"
    ON public.grounds FOR SELECT
    USING (is_active = true OR auth.uid() = owner_id);

-- Only users with role = 'owner' can insert grounds for themselves
CREATE POLICY "grounds_insert_owner"
    ON public.grounds FOR INSERT
    TO authenticated
    WITH CHECK (
        auth.uid() = owner_id
        AND EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = auth.uid() AND p.role = 'owner'
        )
    );

-- Owners can update only their own grounds
CREATE POLICY "grounds_update_own"
    ON public.grounds FOR UPDATE
    TO authenticated
    USING (auth.uid() = owner_id)
    WITH CHECK (auth.uid() = owner_id);

-- Owners can delete only their own grounds
CREATE POLICY "grounds_delete_own"
    ON public.grounds FOR DELETE
    TO authenticated
    USING (auth.uid() = owner_id);

-- =============================================================================
-- 3. GROUND IMAGES POLICIES
-- =============================================================================

-- Anyone can view images of active grounds (or owners of their own grounds)
CREATE POLICY "ground_images_select_public"
    ON public.ground_images FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM public.grounds g
            WHERE g.id = ground_id AND (g.is_active = true OR g.owner_id = auth.uid())
        )
    );

-- Only the ground owner can add/update/delete images for their ground
CREATE POLICY "ground_images_insert_owner"
    ON public.ground_images FOR INSERT
    TO authenticated
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM public.grounds g
            WHERE g.id = ground_id AND g.owner_id = auth.uid()
        )
    );

CREATE POLICY "ground_images_delete_owner"
    ON public.ground_images FOR DELETE
    TO authenticated
    USING (
        EXISTS (
            SELECT 1 FROM public.grounds g
            WHERE g.id = ground_id AND g.owner_id = auth.uid()
        )
    );

-- =============================================================================
-- 4. BOOKINGS POLICIES
-- =============================================================================

-- Customers can read their own bookings; Owners can read bookings for their grounds
CREATE POLICY "bookings_select_customer_or_owner"
    ON public.bookings FOR SELECT
    TO authenticated
    USING (auth.uid() = customer_id OR auth.uid() = owner_id);

-- Direct INSERT is allowed only for the authenticated customer (prefer create_booking RPC)
CREATE POLICY "bookings_insert_customer"
    ON public.bookings FOR INSERT
    TO authenticated
    WITH CHECK (auth.uid() = customer_id);

-- Customers or owners can update bookings they are party to (prefer update_booking_status RPC)
CREATE POLICY "bookings_update_party"
    ON public.bookings FOR UPDATE
    TO authenticated
    USING (auth.uid() = customer_id OR auth.uid() = owner_id)
    WITH CHECK (auth.uid() = customer_id OR auth.uid() = owner_id);

-- =============================================================================
-- 5. REVIEWS POLICIES
-- =============================================================================

-- Anyone can read reviews
CREATE POLICY "reviews_select_public"
    ON public.reviews FOR SELECT
    USING (true);

-- Authenticated customers can insert reviews for themselves
CREATE POLICY "reviews_insert_own"
    ON public.reviews FOR INSERT
    TO authenticated
    WITH CHECK (auth.uid() = customer_id);

-- Users can update or delete only their own reviews
CREATE POLICY "reviews_update_own"
    ON public.reviews FOR UPDATE
    TO authenticated
    USING (auth.uid() = customer_id)
    WITH CHECK (auth.uid() = customer_id);

CREATE POLICY "reviews_delete_own"
    ON public.reviews FOR DELETE
    TO authenticated
    USING (auth.uid() = customer_id);

-- =============================================================================
-- 6. FAVORITES POLICIES
-- =============================================================================

-- Users can view, add, and remove only their own favorites
CREATE POLICY "favorites_select_own"
    ON public.favorites FOR SELECT
    TO authenticated
    USING (auth.uid() = user_id);

CREATE POLICY "favorites_insert_own"
    ON public.favorites FOR INSERT
    TO authenticated
    WITH CHECK (auth.uid() = user_id);

CREATE POLICY "favorites_delete_own"
    ON public.favorites FOR DELETE
    TO authenticated
    USING (auth.uid() = user_id);
