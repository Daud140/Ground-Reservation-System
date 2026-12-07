-- =============================================================================
-- Seed Data for GroundZero (Matches DemoData in Flutter)
-- Note: Safe to run in local Supabase or Dashboard SQL Editor.
-- =============================================================================

-- 1. Create demo auth users (customer@groundzero.sport & owner@groundzero.sport, password: 123456)
--    The handle_new_user() trigger will automatically populate public.profiles.
DO $$
DECLARE
    v_customer_id uuid := '11111111-1111-1111-1111-111111111111';
    v_owner_id    uuid := '22222222-2222-2222-2222-222222222222';
    v_ground1_id  uuid := 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1';
    v_ground2_id  uuid := 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa2';
    v_ground3_id  uuid := 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa3';
    v_ground4_id  uuid := 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa4';
    v_ground5_id  uuid := 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa5';
    v_ground6_id  uuid := 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa6';
BEGIN
    -- Demo Customer
    INSERT INTO auth.users (
        id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
        raw_app_meta_data, raw_user_meta_data, created_at, updated_at, confirmation_token
    ) VALUES (
        v_customer_id,
        '00000000-0000-0000-0000-000000000000',
        'authenticated',
        'authenticated',
        'customer@groundzero.sport',
        crypt('123456', gen_salt('bf')),
        now(),
        '{"provider":"email","providers":["email"]}',
        '{"full_name":"Ali Raza","phone":"+92 300 1234567","role":"customer"}',
        now(),
        now(),
        ''
    ) ON CONFLICT (id) DO NOTHING;

    -- Demo Owner
    INSERT INTO auth.users (
        id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
        raw_app_meta_data, raw_user_meta_data, created_at, updated_at, confirmation_token
    ) VALUES (
        v_owner_id,
        '00000000-0000-0000-0000-000000000000',
        'authenticated',
        'authenticated',
        'owner@groundzero.sport',
        crypt('123456', gen_salt('bf')),
        now(),
        '{"provider":"email","providers":["email"]}',
        '{"full_name":"Hamza Malik","phone":"+92 333 5123456","role":"owner"}',
        now(),
        now(),
        ''
    ) ON CONFLICT (id) DO NOTHING;

    -- 2. Seed Grounds
    INSERT INTO public.grounds (
        id, owner_id, name, sport_type, location, address, surface_type,
        price_per_hour, rating, reviews_count, open_time, close_time,
        facilities, description, is_active
    ) VALUES
    (
        v_ground1_id, v_owner_id,
        'Rawal Sports Arena', 'futsal',
        'F-7 Markaz, Islamabad', 'Plot 14, College Road, Sector F-7 Markaz, Islamabad',
        'FIFA Synthetic 50mm', 3500.00, 4.9, 2, '07:00', '02:00',
        ARRAY['FIFA Grade Turf','LED Floodlights','Dressing Rooms','Showers','Cafeteria','Secure Parking'],
        'Premier 5-a-side and 7-a-side synthetic astroturf in the heart of Islamabad. Features international standard shock pads, pristine white boundary markings, and a vibrant sports café.',
        true
    ),
    (
        v_ground2_id, v_owner_id,
        'Margalla Turf Club', 'football',
        'E-11/4, Islamabad', 'Main Margalla Hill Road, Sector E-11/4, Islamabad',
        'Natural Grass Field', 5500.00, 4.8, 1, '06:00', '23:00',
        ARRAY['Natural Grass Field','Stadium Floodlights','Spectator Stands','Locker Rooms','Cafeteria'],
        'Breathtaking 11-a-side football stadium nestled at the foot of Margalla Hills. Enjoy refreshing mountain breeze and tournament-grade natural grass.',
        true
    ),
    (
        v_ground3_id, v_owner_id,
        'Capital Padel Club', 'padel',
        'F-10/2, Islamabad', 'Street 22, Sector F-10/2, Islamabad',
        'Pro Blue Padel Turf', 4500.00, 4.9, 1, '08:00', '00:00',
        ARRAY['Panoramic Glass Courts','LED Floodlights','Racket Rental','Lounge','Free Parking'],
        'Panoramic Italian glass walls with crystal clear ball visibility and pro blue turf.',
        true
    ),
    (
        v_ground4_id, v_owner_id,
        'Ayub Park Cricket Ground', 'cricket',
        'Jhelum Road, Rawalpindi', 'Ayub National Park Sports Complex, Rawalpindi',
        'Turf Wicket', 4000.00, 4.7, 0, '06:00', '22:00',
        ARRAY['Turf Wicket','Night Floodlights','Pavilion Seating','Parking','Cafeteria'],
        'True-bounce center wicket ideal for both tape ball and hard ball cricket matches.',
        true
    ),
    (
        v_ground5_id, v_owner_id,
        'Bahria Ace Tennis Academy', 'tennis',
        'Bahria Town Phase 4, Islamabad', 'Civic Center, Bahria Town Phase 4, Islamabad',
        'Acrylic Hard Court', 2800.00, 4.6, 0, '07:00', '23:00',
        ARRAY['Hard Court','Floodlights','Coaching','Locker Rooms','Parking'],
        'ITF-grade acrylic hard courts with evening floodlights and coaching facilities.',
        true
    ),
    (
        v_ground6_id, v_owner_id,
        'Islamabad Hoop Court', 'basketball',
        'Blue Area, Islamabad', 'Sector G-6/F-6 Green Belt, Blue Area, Islamabad',
        'Outdoor Pro Acrylic', 2500.00, 4.7, 0, '07:00', '23:00',
        ARRAY['FIBA Backboards','Floodlights','Seating','Drinking Water'],
        'Full-court basketball arena with tempered glass backboards and night lighting.',
        true
    )
    ON CONFLICT (id) DO NOTHING;

    -- 3. Seed Ground Images (using bundled asset paths as fallback URLs; owners can also upload to Supabase Storage)
    INSERT INTO public.ground_images (ground_id, image_url, display_order) VALUES
        (v_ground1_id, 'assets/images/ground_futsal_rawal.jpg', 0),
        (v_ground2_id, 'assets/images/ground_football_margalla.jpg', 0),
        (v_ground3_id, 'assets/images/ground_padel_capital.jpg', 0),
        (v_ground4_id, 'assets/images/ground_cricket_ayub.jpg', 0),
        (v_ground5_id, 'assets/images/ground_tennis_bahria.jpg', 0),
        (v_ground6_id, 'assets/images/ground_basketball_isb.jpg', 0)
    ON CONFLICT DO NOTHING;

    -- 4. Seed Sample Reviews
    INSERT INTO public.reviews (ground_id, customer_id, rating, comment) VALUES
        (v_ground1_id, v_customer_id, 5.0, 'Amazing pitch quality, floodlights are super bright and ball roll is smooth!'),
        (v_ground1_id, v_customer_id, 4.8, 'Well maintained locker rooms and friendly management staff.'),
        (v_ground2_id, v_customer_id, 4.8, 'Best 11-a-side grass pitch in Islamabad with Margalla views.'),
        (v_ground3_id, v_customer_id, 4.9, 'Top-notch panoramic glass padel courts.')
    ON CONFLICT DO NOTHING;

    -- 5. Seed Sample Bookings
    INSERT INTO public.bookings (
        booking_code, ground_id, customer_id, owner_id, court_name,
        booking_date, time_slot, base_price, service_fee, discount_amount,
        total_price, status, payment_method, qr_code_data
    ) VALUES
    (
        'GZ-789254', v_ground1_id, v_customer_id, v_owner_id, 'Pitch A (5v5)',
        CURRENT_DATE + 1, '09:00 AM - 10:00 AM', 3500.00, 200.00, 500.00,
        3200.00, 'confirmed', 'JazzCash / EasyPaisa',
        'GROUNDZERO-GZ-789254-' || v_ground1_id::text
    ),
    (
        'GZ-441092', v_ground2_id, v_customer_id, v_owner_id, 'Pitch B (7v7)',
        CURRENT_DATE + 2, '08:00 PM - 09:00 PM', 5500.00, 200.00, 500.00,
        5200.00, 'pending', 'EasyPaisa',
        'GROUNDZERO-GZ-441092-' || v_ground2_id::text
    )
    ON CONFLICT (booking_code) DO NOTHING;

    -- 6. Seed Sample Favorite
    INSERT INTO public.favorites (user_id, ground_id)
    VALUES (v_customer_id, v_ground1_id)
    ON CONFLICT DO NOTHING;
END $$;
