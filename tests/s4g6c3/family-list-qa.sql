   IF jsonb_array_length(public.schoolnet_bulletin_v2_pilot_my_published_bulletins())<>1
    OR public.schoolnet_bulletin_v2_pilot_my_published_bulletins()->0->>'caseId' IS DISTINCT FROM case_id_value::text
    OR public.schoolnet_bulletin_v2_pilot_my_published_bulletins()->0->>'publicationId' IS DISTINCT FROM publication::text
    OR (public.schoolnet_bulletin_v2_pilot_my_published_bulletins()->0) ? 'sha256'
    OR (public.schoolnet_bulletin_v2_pilot_my_published_bulletins()->0) ? 'objectPath'
    OR (public.schoolnet_bulletin_v2_pilot_my_published_bulletins()->0) ? 'studentId'
   THEN RAISE EXCEPTION 'C3C_PARENT_LIST';END IF;
