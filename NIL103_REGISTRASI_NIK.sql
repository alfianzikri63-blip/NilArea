-- NIL103 | Registrasi NIK mandiri. Jalankan hanya di project NIL Area.
-- Prasyarat: NIL102 installer sudah berhasil. Tidak menghapus atau mengubah laporan.
-- Auth: Enable Email, Allow new users to sign up ON, Confirm email OFF.
-- Penting: siapa pun yang dapat mendaftar NIK valid secara format mendapat akses editor area bersama.
BEGIN;
CREATE OR REPLACE FUNCTION nil_private.enroll_new_nik_user()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  -- Trigger hanya pada penciptaan akun; tidak dapat dipanggil dari client.
  -- Role tidak pernah berasal dari user_metadata.
  IF NEW.email ~ '^nik-[0-9]{4,20}@nik[.]nilarea[.]example[.]com$' THEN
    INSERT INTO public.nil_members (workspace_id, user_id, role)
    VALUES ('nil-area-12', NEW.id, 'editor')
    ON CONFLICT (workspace_id,user_id) DO NOTHING;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION nil_private.enroll_new_nik_user() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS nil_enroll_new_nik_user ON auth.users;
CREATE TRIGGER nil_enroll_new_nik_user
AFTER INSERT ON auth.users
FOR EACH ROW EXECUTE FUNCTION nil_private.enroll_new_nik_user();
COMMIT;
-- Verifikasi trigger (tidak menampilkan NIK/password/laporan).
SELECT tgname AS trigger_name, tgenabled AS enabled
FROM pg_catalog.pg_trigger
WHERE tgrelid = 'auth.users'::regclass AND tgname = 'nil_enroll_new_nik_user';
