-- NIL Area 1.0.2. Jalankan hanya di project nicorzhqjdpodpjplwjw.
-- Instalasi baru, tidak mengimpor data RPM. Tidak menghapus data NIL.
BEGIN;
CREATE SCHEMA IF NOT EXISTS nil_private;
REVOKE ALL ON SCHEMA nil_private FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA nil_private TO authenticated;

CREATE TABLE IF NOT EXISTS public.nil_members (
 workspace_id text NOT NULL CHECK (workspace_id = 'nil-area-12'),
 user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
 role text NOT NULL CHECK (role IN ('editor','viewer')),
 PRIMARY KEY (workspace_id,user_id)
);
CREATE TABLE IF NOT EXISTS public.nil_records (
 workspace_id text NOT NULL CHECK (workspace_id = 'nil-area-12'),
 id text NOT NULL CHECK (length(id) BETWEEN 1 AND 1024),
 value jsonb NOT NULL CHECK (jsonb_typeof(value) = 'object'),
 version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
 updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY (workspace_id,id)
);
CREATE INDEX IF NOT EXISTS nil_records_delta_idx ON public.nil_records(workspace_id,updated_at,id);
CREATE TABLE IF NOT EXISTS nil_private.quota_daily (
 day date PRIMARY KEY, bytes bigint NOT NULL CHECK(bytes >= 0)
);
ALTER TABLE public.nil_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.nil_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE nil_private.quota_daily ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.nil_members, public.nil_records, nil_private.quota_daily FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.nil_members, public.nil_records TO authenticated;
DROP POLICY IF EXISTS nil_read_self ON public.nil_members;
CREATE POLICY nil_read_self ON public.nil_members FOR SELECT TO authenticated USING (user_id = (SELECT auth.uid()));
DROP POLICY IF EXISTS nil_read_member ON public.nil_records;
CREATE POLICY nil_read_member ON public.nil_records FOR SELECT TO authenticated USING (
 EXISTS(SELECT 1 FROM public.nil_members m WHERE m.workspace_id = nil_records.workspace_id AND m.user_id = (SELECT auth.uid()))
);

-- Direct writes are denied to browser roles. Private functions enforce membership
-- and compare-and-swap; exposed RPC wrappers run as invoker.
CREATE OR REPLACE FUNCTION nil_private.require_member(p_workspace_id text, p_editor boolean)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
 IF auth.uid() IS NULL OR p_workspace_id IS DISTINCT FROM 'nil-area-12' OR NOT EXISTS (
  SELECT 1 FROM public.nil_members m WHERE m.workspace_id=p_workspace_id AND m.user_id=auth.uid()
  AND (NOT p_editor OR m.role='editor')
 ) THEN RAISE EXCEPTION 'NIL: akses workspace ditolak' USING ERRCODE='42501'; END IF;
END; $$;

CREATE OR REPLACE FUNCTION nil_private.commit_records(p_workspace_id text,p_changes jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE c jsonb; rid text; expected bigint; new_version bigint; results jsonb := '[]'::jsonb;
BEGIN
 PERFORM nil_private.require_member(p_workspace_id,true);
 IF p_changes IS NULL OR jsonb_typeof(p_changes) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'Batch NIL tidak valid' USING ERRCODE='22023'; END IF;
 IF jsonb_array_length(p_changes) NOT BETWEEN 1 AND 75 THEN RAISE EXCEPTION 'Batch NIL harus 1-75 dokumen' USING ERRCODE='22023'; END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('nil:'||p_workspace_id,0));
 FOR c IN SELECT e FROM pg_catalog.jsonb_array_elements(p_changes) e LOOP
  rid:=c->>'id';
  IF rid IS NULL OR length(rid) NOT BETWEEN 1 AND 1024 OR rid='catalog_sync' OR NOT (rid='area_config' OR left(rid,3) IN ('st_','it_'))
   OR jsonb_typeof(c->'value') IS DISTINCT FROM 'object' OR NOT (c ? 'expected_version') THEN
   RAISE EXCEPTION 'Dokumen NIL tidak valid: %',rid USING ERRCODE='22023'; END IF;
  IF c->>'expected_version' IS NULL THEN
   INSERT INTO public.nil_records(workspace_id,id,value) VALUES(p_workspace_id,rid,c->'value')
   ON CONFLICT (workspace_id,id) DO NOTHING RETURNING version INTO new_version;
   IF NOT FOUND THEN RAISE EXCEPTION 'Konflik dokumen NIL: %',rid USING ERRCODE='P0001'; END IF;
  ELSE
   IF (c->>'expected_version') !~ '^[1-9][0-9]{0,18}$' THEN RAISE EXCEPTION 'Versi tidak valid' USING ERRCODE='22023'; END IF;
   expected:=(c->>'expected_version')::bigint;
   UPDATE public.nil_records SET value=c->'value',version=version+1,updated_at=pg_catalog.clock_timestamp()
   WHERE workspace_id=p_workspace_id AND id=rid AND version=expected RETURNING version INTO new_version;
   IF NOT FOUND THEN RAISE EXCEPTION 'Konflik versi NIL: %',rid USING ERRCODE='P0001'; END IF;
  END IF;
  results:=results||pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object('id',rid,'version',new_version));
 END LOOP;
 RETURN pg_catalog.jsonb_build_object('writeResults',results);
END; $$;

CREATE OR REPLACE FUNCTION nil_private.delete_catalog(p_workspace_id text,p_items jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE c jsonb; rid text; n integer:=0;
BEGIN
 PERFORM nil_private.require_member(p_workspace_id,true);
 IF p_items IS NULL OR jsonb_typeof(p_items) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'Batch hapus tidak valid' USING ERRCODE='22023'; END IF;
 IF jsonb_array_length(p_items) NOT BETWEEN 1 AND 75 THEN RAISE EXCEPTION 'Batch hapus harus 1-75 PLU' USING ERRCODE='22023'; END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('nil:'||p_workspace_id,0));
 FOR c IN SELECT e FROM pg_catalog.jsonb_array_elements(p_items) e LOOP
  rid:=c->>'id';
  IF rid IS NULL OR left(rid,3)<>'it_' OR (c->>'expected_version') IS NULL OR (c->>'expected_version') !~ '^[1-9][0-9]{0,18}$' THEN
   RAISE EXCEPTION 'ID atau versi PLU tidak valid' USING ERRCODE='22023'; END IF;
  DELETE FROM public.nil_records WHERE workspace_id=p_workspace_id AND id=rid AND version=(c->>'expected_version')::bigint;
  IF NOT FOUND THEN RAISE EXCEPTION 'Konflik hapus PLU NIL: %',rid USING ERRCODE='P0001'; END IF;
  n:=n+1;
 END LOOP;
 -- Marker wajib untuk perangkat lain yang membaca delta.
 INSERT INTO public.nil_records AS r(workspace_id,id,value) VALUES(p_workspace_id,'catalog_sync',pg_catalog.jsonb_build_object('type','catalog-sync','changedAt',pg_catalog.clock_timestamp()))
 ON CONFLICT (workspace_id,id) DO UPDATE SET value=excluded.value,version=r.version+1,updated_at=pg_catalog.clock_timestamp();
 RETURN pg_catalog.jsonb_build_object('deleted',n);
END; $$;

CREATE OR REPLACE FUNCTION nil_private.database_usage(p_workspace_id text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
 PERFORM nil_private.require_member(p_workspace_id,false);
 RETURN pg_catalog.jsonb_build_object('bytes',pg_catalog.pg_database_size(pg_catalog.current_database()));
END; $$;
CREATE OR REPLACE FUNCTION nil_private.quota_daily_status(p_workspace_id text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE b bigint; hist jsonb; t timestamptz:=pg_catalog.clock_timestamp();
BEGIN
 PERFORM nil_private.require_member(p_workspace_id,true);
 b:=pg_catalog.pg_database_size(pg_catalog.current_database());
 INSERT INTO nil_private.quota_daily(day,bytes) VALUES((t AT TIME ZONE 'Asia/Jakarta')::date,b)
 ON CONFLICT (day) DO UPDATE SET bytes=excluded.bytes;
 SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('date',q.day,'bytes',q.bytes) ORDER BY q.day),'[]'::jsonb) INTO hist
 FROM (SELECT day,bytes FROM nil_private.quota_daily ORDER BY day DESC LIMIT 90) q;
 RETURN pg_catalog.jsonb_build_object('bytes',b,'checkedAt',t,'history',hist);
END; $$;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA nil_private FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION nil_private.commit_records(text,jsonb),nil_private.delete_catalog(text,jsonb),nil_private.database_usage(text),nil_private.quota_daily_status(text) TO authenticated;

CREATE OR REPLACE FUNCTION public.nil_commit(p_workspace_id text,p_changes jsonb)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path = '' AS $$ SELECT nil_private.commit_records(p_workspace_id,p_changes); $$;
CREATE OR REPLACE FUNCTION public.nil_delete_catalog_items(p_workspace_id text,p_items jsonb)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path = '' AS $$ SELECT nil_private.delete_catalog(p_workspace_id,p_items); $$;
CREATE OR REPLACE FUNCTION public.nil_database_usage(p_workspace_id text)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path = '' AS $$ SELECT nil_private.database_usage(p_workspace_id); $$;
CREATE OR REPLACE FUNCTION public.nil_quota_daily_status(p_workspace_id text)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path = '' AS $$ SELECT nil_private.quota_daily_status(p_workspace_id); $$;
REVOKE ALL ON FUNCTION public.nil_commit(text,jsonb),public.nil_delete_catalog_items(text,jsonb),public.nil_database_usage(text),public.nil_quota_daily_status(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.nil_commit(text,jsonb),public.nil_delete_catalog_items(text,jsonb),public.nil_database_usage(text),public.nil_quota_daily_status(text) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;

-- Verifikasi objek dan RLS (tanpa membaca laporan).
SELECT tablename,rowsecurity FROM pg_catalog.pg_tables WHERE schemaname='public' AND tablename IN ('nil_members','nil_records') ORDER BY tablename;
