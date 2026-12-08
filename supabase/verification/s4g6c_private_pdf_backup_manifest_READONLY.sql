-- MANUAL READ ONLY. Export result privately to the owner's PC only.
-- Never commit result or include it in chat. No Storage bytes are returned.
BEGIN READ ONLY;
SELECT jsonb_build_object('bucket','schoolnet-v2-pilot-private-pdf','files',
 coalesce(jsonb_agg(jsonb_build_object('objectPath',a.object_path,'objectFingerprint',a.object_fingerprint,'filename',split_part(a.object_path,'/',6),'bytes',a.bytes,'sha256',a.pdf_sha256,'revision',a.document_revision) ORDER BY a.document_revision),'[]'::jsonb)) AS private_pdf_manifest
FROM schoolnet_private.school_bulletin_v2_pdf_artifacts a
JOIN storage.objects o ON o.bucket_id=a.bucket_id AND o.name=a.object_path
JOIN storage.buckets b ON b.id=a.bucket_id AND NOT b.public
WHERE a.bucket_id='schoolnet-v2-pilot-private-pdf'
AND (o.metadata->>'size')::bigint=a.bytes
AND schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes)=a.object_fingerprint;
COMMIT;
