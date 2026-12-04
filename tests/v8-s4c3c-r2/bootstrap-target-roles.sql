-- Target has its own cluster roles. The full schema is recovered ONLY from pg_dump.
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE service_role NOLOGIN;
