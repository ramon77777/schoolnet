-- Snapshot only in disposable PostgreSQL fixture.
CREATE TEMP TABLE performance_before AS
SELECT prosrc, proacl, prosecdef, provolatile, proconfig
FROM pg_proc WHERE oid='schoolnet_private.s4e3_pairs(uuid,uuid)'::regprocedure;
