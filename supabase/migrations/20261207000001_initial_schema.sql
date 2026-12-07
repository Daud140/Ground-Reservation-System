-- =============================================================================
-- Migration 00001: Initial Schema, Constraints, Indexes, Triggers & RPCs
-- GroundZero (Ground Reservation System)
-- =============================================================================

-- Enable required extensions
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- =============================================================================
-- 1. TABLES
-- =============================================================================

-- 1.1 Profiles (1:1 extension of auth.users)
CREATE TABLE IF NOT EXISTS public.profiles (
    id          uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    full_name   text NOT NULL,
    email       text NOT NULL UNIQUE,
    phone       text NOT NULL DEFAULT '',
    role        text NOT NULL DEFAULT 'customer'
                CHECK (role IN ('customer', 'owner')),
    avatar_url  text,
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now()
);

-- 1.2 Grounds
CREATE TABLE IF NOT EXISTS public.grounds (
    id                   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    owner_id             uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    name                 text NOT NULL,
    sport_type           text NOT NULL
                         CHECK (sport_type IN ('football', 'cricket', 'futsal', 'padel', 'tennis', 'basketball')),
    location             text NOT NULL,
    address              text NOT NULL,
    surface_type         text NOT NULL DEFAULT 'Artificial Grass 50mm',
    price_per_hour       numeric(10, 2) NOT NULL CHECK (price_per_hour > 0),
    rating               numeric(3, 2) NOT NULL DEFAULT 0.00 CHECK (rating >= 0 AND rating <= 5),
    reviews_count        integer NOT NULL DEFAULT 0 CHECK (reviews_count >= 0),
    open_time            text NOT NULL DEFAULT '08:00',
    close_time           text NOT NULL DEFAULT '23:00',
    facilities           text[] NOT NULL DEFAULT '{}',
    description          text NOT NULL DEFAULT '',
    is_active            boolean NOT NULL DEFAULT true,
    weekday_open         boolean NOT NULL DEFAULT true,
    weekend_open         boolean NOT NULL DEFAULT true,
    peak_hour_surcharge  boolean NOT NULL DEFAULT true,
    created_at           timestamptz NOT NULL DEFAULT now(),
    updated_at           timestamptz NOT NULL DEFAULT now()
);

-- 1.3 Ground Images (1:N from grounds)
CREATE TABLE IF NOT EXISTS public.ground_images (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    ground_id      uuid NOT NULL REFERENCES public.grounds(id) ON DELETE CASCADE,
    image_url      text NOT NULL,
    display_order  integer NOT NULL DEFAULT 0,
    created_at     timestamptz NOT NULL DEFAULT now()
);

-- 1.4 Bookings (N:1 to grounds and profiles)
CREATE TABLE IF NOT EXISTS public.bookings (
    id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    booking_code     text NOT NULL UNIQUE,
    ground_id        uuid NOT NULL REFERENCES public.grounds(id) ON DELETE RESTRICT,
    customer_id      uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    owner_id         uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    court_name       text NOT NULL DEFAULT 'Pitch A (5v5)',
    booking_date     date NOT NULL,
    time_slot        text NOT NULL,
    base_price       numeric(10, 2) NOT NULL CHECK (base_price >= 0),
    service_fee      numeric(10, 2) NOT NULL DEFAULT 200.00 CHECK (service_fee >= 0),
    discount_amount  numeric(10, 2) NOT NULL DEFAULT 500.00 CHECK (discount_amount >= 0),
    total_price      numeric(10, 2) NOT NULL CHECK (total_price >= 0),
    status           text NOT NULL DEFAULT 'pending'
                     CHECK (status IN ('pending', 'confirmed', 'rejected', 'completed', 'cancelled')),
    payment_method   text NOT NULL DEFAULT 'JazzCash / EasyPaisa',
    qr_code_data     text NOT NULL,
    created_at       timestamptz NOT NULL DEFAULT now(),
    updated_at       timestamptz NOT NULL DEFAULT now()
);

-- 1.5 Reviews (N:1 to grounds and profiles)
CREATE TABLE IF NOT EXISTS public.reviews (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    ground_id    uuid NOT NULL REFERENCES public.grounds(id) ON DELETE CASCADE,
    customer_id  uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    rating       numeric(2, 1) NOT NULL CHECK (rating >= 1.0 AND rating <= 5.0),
    comment      text NOT NULL,
    created_at   timestamptz NOT NULL DEFAULT now()
);

-- 1.6 Favorites (M:N between profiles and grounds)
CREATE TABLE IF NOT EXISTS public.favorites (
    user_id     uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    ground_id   uuid NOT NULL REFERENCES public.grounds(id) ON DELETE CASCADE,
    created_at  timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, ground_id)
);

-- =============================================================================
-- 2. INDEXES
-- =============================================================================

-- Grounds indexes for search, filtering, and owner lookup
CREATE INDEX IF NOT EXISTS idx_grounds_owner_id ON public.grounds(owner_id);
CREATE INDEX IF NOT EXISTS idx_grounds_sport_type ON public.grounds(sport_type);
CREATE INDEX IF NOT EXISTS idx_grounds_active_rating ON public.grounds(is_active, rating DESC);
CREATE INDEX IF NOT EXISTS idx_grounds_price ON public.grounds(price_per_hour);

-- Ground images index
CREATE INDEX IF NOT EXISTS idx_ground_images_ground_id ON public.ground_images(ground_id, display_order);

-- Bookings indexes for customer, owner, and slot availability queries
CREATE INDEX IF NOT EXISTS idx_bookings_customer_id ON public.bookings(customer_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_bookings_owner_id ON public.bookings(owner_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_bookings_ground_date ON public.bookings(ground_id, booking_date);

-- CRITICAL: Partial unique index preventing double-booking of the same ground, court, date, and slot
CREATE UNIQUE INDEX IF NOT EXISTS idx_bookings_no_double_booking
    ON public.bookings (ground_id, court_name, booking_date, time_slot)
    WHERE status IN ('pending', 'confirmed');

-- Reviews index
CREATE INDEX IF NOT EXISTS idx_reviews_ground_id ON public.reviews(ground_id, created_at DESC);

-- =============================================================================
-- 3. UTILITY TRIGGERS (updated_at, profile creation, role guard, rating sync)
-- =============================================================================

-- 3.1 Auto-update updated_at column
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_profiles_updated_at
    BEFORE UPDATE ON public.profiles
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_grounds_updated_at
    BEFORE UPDATE ON public.grounds
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_bookings_updated_at
    BEFORE UPDATE ON public.bookings
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 3.2 Automatically create a profile row when a new auth.users account is created
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_role text;
    v_name text;
    v_phone text;
BEGIN
    v_role := COALESCE(NEW.raw_user_meta_data->>'role', 'customer');
    IF v_role NOT IN ('customer', 'owner') THEN
        v_role := 'customer';
    END IF;

    v_name := COALESCE(NULLIF(TRIM(NEW.raw_user_meta_data->>'full_name'), ''), split_part(NEW.email, '@', 1));
    v_phone := COALESCE(NEW.raw_user_meta_data->>'phone', '');

    INSERT INTO public.profiles (id, full_name, email, phone, role)
    VALUES (NEW.id, v_name, LOWER(NEW.email), v_phone, v_role)
    ON CONFLICT (id) DO NOTHING;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
    AFTER INSERT ON auth.users
    FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- 3.3 Prevent ordinary users from changing their own role via direct UPDATE
CREATE OR REPLACE FUNCTION public.prevent_role_escalation()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.role IS DISTINCT FROM OLD.role AND auth.uid() IS NOT NULL THEN
        RAISE EXCEPTION 'Permission denied: users cannot change their own role.';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_prevent_role_escalation
    BEFORE UPDATE ON public.profiles
    FOR EACH ROW EXECUTE FUNCTION public.prevent_role_escalation();

-- 3.4 Automatically recalculate ground rating and reviews_count on review changes
CREATE OR REPLACE FUNCTION public.recalculate_ground_rating()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_ground_id uuid;
BEGIN
    v_ground_id := COALESCE(NEW.ground_id, OLD.ground_id);

    UPDATE public.grounds
    SET
        rating = COALESCE((SELECT ROUND(AVG(rating)::numeric, 2) FROM public.reviews WHERE ground_id = v_ground_id), 0.00),
        reviews_count = (SELECT COUNT(*) FROM public.reviews WHERE ground_id = v_ground_id)
    WHERE id = v_ground_id;

    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_recalculate_ground_rating
    AFTER INSERT OR UPDATE OR DELETE ON public.reviews
    FOR EACH ROW EXECUTE FUNCTION public.recalculate_ground_rating();

-- =============================================================================
-- 4. ATOMIC BOOKING & REVENUE RPC FUNCTIONS
-- =============================================================================

-- 4.1 Atomic create_booking RPC: validates date, locks ground, computes trusted price, prevents double-booking
CREATE OR REPLACE FUNCTION public.create_booking(
    p_ground_id      uuid,
    p_court_name     text,
    p_booking_date   date,
    p_time_slot      text,
    p_payment_method text DEFAULT 'JazzCash / EasyPaisa',
    p_status         text DEFAULT 'confirmed'
)
RETURNS public.bookings
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_customer_id    uuid;
    v_ground         public.grounds%ROWTYPE;
    v_booking_code   text;
    v_qr_data        text;
    v_base_price     numeric(10, 2);
    v_service_fee    numeric(10, 2) := 200.00;
    v_discount       numeric(10, 2) := 500.00;
    v_total_price    numeric(10, 2);
    v_conflict       boolean;
    v_new_booking    public.bookings%ROWTYPE;
BEGIN
    v_customer_id := auth.uid();
    IF v_customer_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required to create a booking.';
    END IF;

    IF p_booking_date < CURRENT_DATE THEN
        RAISE EXCEPTION 'Cannot book a slot for a past date.';
    END IF;

    IF p_status NOT IN ('pending', 'confirmed') THEN
        p_status := 'confirmed';
    END IF;

    -- Fetch ground and verify it is active
    SELECT * INTO v_ground
    FROM public.grounds
    WHERE id = p_ground_id AND is_active = true
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Ground not found or is currently not accepting bookings.';
    END IF;

    -- Check for conflicting active booking
    SELECT EXISTS (
        SELECT 1
        FROM public.bookings
        WHERE ground_id = p_ground_id
          AND court_name = p_court_name
          AND booking_date = p_booking_date
          AND time_slot = p_time_slot
          AND status IN ('pending', 'confirmed')
    ) INTO v_conflict;

    IF v_conflict THEN
        RAISE EXCEPTION 'Double-booking prevented: This slot (%) is already reserved.', p_time_slot;
    END IF;

    -- Trusted server-side price calculation (never trust client price)
    v_base_price := v_ground.price_per_hour;
    v_total_price := GREATEST(0, v_base_price + v_service_fee - v_discount);

    v_booking_code := 'GZ-' || UPPER(SUBSTRING(REPLACE(gen_random_uuid()::text, '-', ''), 1, 6));
    v_qr_data := 'GROUNDZERO-' || v_booking_code || '-' || p_ground_id::text || '-' || p_booking_date::text;

    INSERT INTO public.bookings (
        booking_code,
        ground_id,
        customer_id,
        owner_id,
        court_name,
        booking_date,
        time_slot,
        base_price,
        service_fee,
        discount_amount,
        total_price,
        status,
        payment_method,
        qr_code_data
    )
    VALUES (
        v_booking_code,
        p_ground_id,
        v_customer_id,
        v_ground.owner_id,
        COALESCE(NULLIF(TRIM(p_court_name), ''), 'Pitch A (5v5)'),
        p_booking_date,
        p_time_slot,
        v_base_price,
        v_service_fee,
        v_discount,
        v_total_price,
        p_status,
        COALESCE(NULLIF(TRIM(p_payment_method), ''), 'JazzCash / EasyPaisa'),
        v_qr_data
    )
    RETURNING * INTO v_new_booking;

    RETURN v_new_booking;
END;
$$;

-- 4.2 Atomic update_booking_status RPC with strict role & state-transition checks
CREATE OR REPLACE FUNCTION public.update_booking_status(
    p_booking_id uuid,
    p_new_status text
)
RETURNS public.bookings
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid     uuid;
    v_booking public.bookings%ROWTYPE;
    v_updated public.bookings%ROWTYPE;
BEGIN
    v_uid := auth.uid();
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required.';
    END IF;

    SELECT * INTO v_booking
    FROM public.bookings
    WHERE id = p_booking_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Booking not found.';
    END IF;

    -- Customer permissions: can only cancel their own pending/confirmed booking
    IF v_uid = v_booking.customer_id THEN
        IF p_new_status <> 'cancelled' OR v_booking.status NOT IN ('pending', 'confirmed') THEN
            RAISE EXCEPTION 'Customers can only cancel pending or confirmed bookings.';
        END IF;
    -- Owner permissions: can confirm/reject pending, or complete/cancel confirmed
    ELSIF v_uid = v_booking.owner_id THEN
        IF v_booking.status = 'pending' AND p_new_status NOT IN ('confirmed', 'rejected', 'cancelled') THEN
            RAISE EXCEPTION 'Invalid status transition from pending to %.', p_new_status;
        ELSIF v_booking.status = 'confirmed' AND p_new_status NOT IN ('completed', 'cancelled') THEN
            RAISE EXCEPTION 'Invalid status transition from confirmed to %.', p_new_status;
        ELSIF v_booking.status IN ('rejected', 'completed', 'cancelled') THEN
            RAISE EXCEPTION 'Cannot change status of a finalized booking.';
        END IF;
    ELSE
        RAISE EXCEPTION 'Permission denied: you are not authorized to update this booking.';
    END IF;

    UPDATE public.bookings
    SET status = p_new_status
    WHERE id = p_booking_id
    RETURNING * INTO v_updated;

    RETURN v_updated;
END;
$$;

-- 4.3 Public slot availability query (returns only booked slots without exposing customer PII)
CREATE OR REPLACE FUNCTION public.get_booked_slots(
    p_ground_id    uuid,
    p_booking_date date,
    p_court_name   text DEFAULT NULL
)
RETURNS TABLE (
    court_name text,
    time_slot  text,
    status     text
)
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT b.court_name, b.time_slot, b.status
    FROM public.bookings b
    WHERE b.ground_id = p_ground_id
      AND b.booking_date = p_booking_date
      AND b.status IN ('pending', 'confirmed')
      AND (p_court_name IS NULL OR b.court_name = p_court_name);
$$;

-- 4.4 Owner confirmed revenue aggregate RPC
CREATE OR REPLACE FUNCTION public.get_owner_revenue(p_owner_id uuid DEFAULT auth.uid())
RETURNS numeric
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT COALESCE(SUM(total_price), 0.00)
    FROM public.bookings
    WHERE owner_id = COALESCE(p_owner_id, auth.uid())
      AND status IN ('confirmed', 'completed');
$$;
