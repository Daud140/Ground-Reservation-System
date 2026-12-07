-- =============================================================================
-- Migration 00003: Supabase Storage Buckets & Policies
-- GroundZero (Ground Reservation System)
-- =============================================================================

-- 1. Create public buckets for user avatars and ground photos
INSERT INTO storage.buckets (id, name, public)
VALUES
    ('avatars', 'avatars', true),
    ('ground-images', 'ground-images', true)
ON CONFLICT (id) DO NOTHING;

-- 2. Storage Policies for 'avatars' bucket
CREATE POLICY "avatars_public_read"
    ON storage.objects FOR SELECT
    USING (bucket_id = 'avatars');

CREATE POLICY "avatars_user_upload"
    ON storage.objects FOR INSERT
    TO authenticated
    WITH CHECK (
        bucket_id = 'avatars'
        AND (storage.foldername(name))[1] = auth.uid()::text
    );

CREATE POLICY "avatars_user_update"
    ON storage.objects FOR UPDATE
    TO authenticated
    USING (
        bucket_id = 'avatars'
        AND (storage.foldername(name))[1] = auth.uid()::text
    );

CREATE POLICY "avatars_user_delete"
    ON storage.objects FOR DELETE
    TO authenticated
    USING (
        bucket_id = 'avatars'
        AND (storage.foldername(name))[1] = auth.uid()::text
    );

-- 3. Storage Policies for 'ground-images' bucket
CREATE POLICY "ground_images_storage_public_read"
    ON storage.objects FOR SELECT
    USING (bucket_id = 'ground-images');

CREATE POLICY "ground_images_storage_owner_upload"
    ON storage.objects FOR INSERT
    TO authenticated
    WITH CHECK (
        bucket_id = 'ground-images'
        AND EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = auth.uid() AND p.role = 'owner'
        )
    );

CREATE POLICY "ground_images_storage_owner_delete"
    ON storage.objects FOR DELETE
    TO authenticated
    USING (
        bucket_id = 'ground-images'
        AND owner = auth.uid()
    );
