# SCHOOLNET V9 — S4-E.4 A/B/C candidate (28/12/2026)
 
Qualification only; no production migration, no R2.5 activation, no enrollment changes.
 
- Preserve V1 classes, historical posts and notifications. Reuse class_posts, class_post_reads, existing feed/mutation RPCs and UI. School roles use current year, school/class affiliations, active session and explicit parent links (S4-E.3 people view).
- Teacher author and local school administrator can manage official posts; other eligible staff can read, student/parent only visible audience. Official rows excluded from raw REST; detail, receipt, edit/archive/restore guarded. Generic class notice, dedup per recipient and post; scheduled post notice remains hidden until publish time and audience is rechecked on read.
- Existing school chat authorization preserved. Gate official live, timetable, attendance/justification, assessment/result/submission and class notice rows on current scope. Distinct generic official timetable and attendance notices; legacy emitters preserved in legacy scopes. Archived or revoked content is not deleted; access is withheld. V1 orphaned historical events without source class are retained rather than inferred. R2.5 and report-card publication not changed.
- Shared notification click check uses current authorized row even for already-read items; filters include school event families. Revalidate visible feed and alert lists, and use existing sidebar/layout.
- Qualification: disconnected PostgreSQL with actual existing legacy function definitions and A/B fixtures, S4-E.3 regression plus E4 assertions, UI contract/lint/build. No external secrets, no deployment from CI.
 
Production rollout requires explicit approval after results; any final live recipe uses College Test Code Auto existing data.
