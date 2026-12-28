-- S4-E.3-E performance candidate; do NOT apply to production before authorization.
-- Function-local planner settings only; no data, policy, grants, or body changes.
BEGIN;
ALTER FUNCTION schoolnet_private.s4e3_pairs(uuid,uuid) SET join_collapse_limit TO 1;
ALTER FUNCTION schoolnet_private.s4e3_pairs(uuid,uuid) SET from_collapse_limit TO 1;
COMMIT;
