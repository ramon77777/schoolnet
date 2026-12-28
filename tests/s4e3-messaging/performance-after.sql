SELECT fixture_assert((SELECT count(*)=1 FROM performance_before),'performance baseline present');
SELECT fixture_assert((SELECT p.prosrc=b.prosrc AND p.proacl IS NOT DISTINCT FROM b.proacl AND p.prosecdef=b.prosecdef AND p.provolatile=b.provolatile AND p.proconfig @> ARRAY['join_collapse_limit=1','from_collapse_limit=1'] AND p.proconfig @> b.proconfig
 FROM pg_proc p CROSS JOIN performance_before b WHERE p.oid='schoolnet_private.s4e3_pairs(uuid,uuid)'::regprocedure),'only planner configuration changed; existing ACL and definition intact');
