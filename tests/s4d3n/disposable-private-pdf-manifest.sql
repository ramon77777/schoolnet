-- SCHOOLNET V8 S4-D.6: disposable local Supabase PDF storage manifest.
-- No migration; never apply on hosted Supabase. No publication event or family grant.
DO $guard$
BEGIN
 IF to_regclass('storage.buckets') IS NULL
  OR to_regclass('storage.objects') IS NULL
  OR to_regclass('schoolnet_private.school_bulletin_v2_snapshots') IS NULL
  OR to_regclass('schoolnet_private.school_bulletin_v2_cases') IS NULL
  OR to_regclass('schoolnet_private.school_bulletin_v2_pdf_artifacts') IS NOT NULL
  OR to_regprocedure('public.schoolnet_bulletin_v2_prototype_restart_revision(uuid,integer,text)') IS NULL
  OR (SELECT count(*) FROM public.schoolnet_schools)<>2
  OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_cases)<>0
 THEN
  RAISE EXCEPTION 'S4D6_REQUIRES_FRESH_DISPOSABLE_STORAGE_LAB';
 END IF;
END $guard$;

CREATE TABLE schoolnet_private.school_bulletin_v2_pdf_artifacts (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id),
 case_id uuid NOT NULL,
 snapshot_id uuid NOT NULL,
 document_revision integer NOT NULL CHECK(document_revision BETWEEN 1 AND 50),
 bucket_id text NOT NULL DEFAULT 'schoolnet-v8-s4d6-private-lab'
  CHECK(bucket_id='schoolnet-v8-s4d6-private-lab'),
 object_path text NOT NULL CHECK(length(object_path) BETWEEN 50 AND 400)
  CHECK(object_path NOT LIKE '%..%'),
 pdf_sha256 text NOT NULL CHECK(pdf_sha256 ~ '^[0-9a-f]{64}$'),
 source_digest text NOT NULL CHECK(source_digest ~ '^[0-9a-f]{64}$'),
 bytes integer NOT NULL CHECK(bytes BETWEEN 500 AND 1048576),
 status text NOT NULL DEFAULT 'prepared' CHECK(status='prepared'),
 prepared_at timestamptz NOT NULL DEFAULT now(),
 FOREIGN KEY(school_id,case_id)
  REFERENCES schoolnet_private.school_bulletin_v2_cases(school_id,id),
 FOREIGN KEY(school_id,snapshot_id)
  REFERENCES schoolnet_private.school_bulletin_v2_snapshots(school_id,id),
 UNIQUE(school_id,case_id,document_revision),
 UNIQUE(bucket_id,object_path),
 UNIQUE(school_id,snapshot_id)
);

ALTER TABLE schoolnet_private.school_bulletin_v2_pdf_artifacts
 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_v2_pdf_artifacts
 FROM PUBLIC,anon,authenticated;

CREATE TRIGGER s4d6_pdf_manifest_no_mutation
 BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_v2_pdf_artifacts
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4d3k_immutable();

-- All storage.objects policies are intentionally ABSENT for this bucket:
-- only the trusted LOCAL service_role worker can upload/download.
-- No authenticated or anon role may list/get/insert/copy/sign these PDFs.
-- The bucket is created with public=false via the local Storage API.
SELECT 'S4D6_DISPOSABLE_PRIVATE_PDF_MANIFEST_READY' AS verdict;
