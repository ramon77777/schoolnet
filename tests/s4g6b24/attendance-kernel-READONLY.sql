SELECT 'no_sessions' AS test, (attendance->>'state'='no_sessions' AND attendance->'justifiedAbsences'='null'::jsonb AND attendance->'lateMinutes'='null'::jsonb) IS TRUE AS passed FROM (WITH session_rows(id,session_date,starts_at,ends_at,session_status,linked,mark,minutes_late,justification) AS (SELECT NULL::integer,NULL::date,NULL::time,NULL::time,NULL::text,NULL::boolean,NULL::text,NULL::integer,NULL::text WHERE false)
, marked AS (
 SELECT *, floor(extract(epoch FROM (ends_at-starts_at))/60)::integer AS duration_minutes
 FROM session_rows
 WHERE session_status='closed' AND linked AND starts_at IS NOT NULL AND ends_at>starts_at
), valid AS (
 SELECT * FROM marked WHERE duration_minutes>0 AND mark IN ('present','absent','late')
 AND (mark<>'late' OR (minutes_late>0 AND minutes_late<=duration_minutes))
), totals AS (
 SELECT count(*) FILTER (WHERE session_status='closed') AS closed_count,
 count(*) FILTER (WHERE session_status IN ('open','draft')) AS unfinished_count,
 count(*) FILTER (WHERE session_status='cancelled') AS cancelled_count,
 count(*) FILTER (WHERE session_status<>'cancelled' AND NOT linked) AS unlinked_count
 FROM session_rows
), measured AS (
 SELECT count(*) AS observed_count,
 count(*) FILTER (WHERE mark='present') AS present_count,
 count(*) FILTER (WHERE mark='absent' AND justification='approved') AS justified_count,
 count(*) FILTER (WHERE mark='absent' AND justification='pending') AS pending_count,
 count(*) FILTER (WHERE mark='absent' AND (justification IS NULL OR justification='rejected')) AS unjustified_count,
 count(*) FILTER (WHERE mark='late') AS late_count,
 count(*) FILTER (WHERE mark='late' AND justification='pending') AS pending_late_count,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND justification='approved'),0) AS justified_minutes,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND (justification IS NULL OR justification='rejected')),0) AS unjustified_minutes,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND justification='pending'),0) AS pending_minutes,
 COALESCE(sum(minutes_late) FILTER (WHERE mark='late'),0) AS late_minutes
 FROM valid
), overlap_check AS (
 SELECT EXISTS(SELECT 1 FROM valid a JOIN valid b ON a.id<b.id AND a.session_date=b.session_date
 AND a.starts_at<b.ends_at AND b.starts_at<a.ends_at) AS overlapping
)
SELECT jsonb_build_object(
 'state',CASE WHEN closed_count+unfinished_count=0 THEN 'no_sessions'
 WHEN observed_count<>closed_count OR unfinished_count>0 OR unlinked_count>0 OR pending_count+pending_late_count>0 OR overlapping THEN 'partial'
 ELSE 'observed' END,
 'closedSessions',closed_count,'unfinishedSessions',unfinished_count,'cancelledSessions',cancelled_count,
 'observedSessions',observed_count,'unusableClosedSessions',closed_count-observed_count,'unlinkedSessions',unlinked_count,'overlap',overlapping,
 'present',CASE WHEN observed_count>0 THEN present_count END,
 'justifiedAbsences',CASE WHEN observed_count>0 THEN justified_count END,
 'unjustifiedAbsences',CASE WHEN observed_count>0 THEN unjustified_count END,
 'pendingAbsences',CASE WHEN observed_count>0 THEN pending_count END,
 'late',CASE WHEN observed_count>0 THEN late_count END,
 'pendingLateJustifications',CASE WHEN observed_count>0 THEN pending_late_count END,
 'justifiedMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN justified_minutes END,
 'unjustifiedMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN unjustified_minutes END,
 'pendingMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN pending_minutes END,
 'lateMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN late_minutes END
) AS attendance FROM totals CROSS JOIN measured CROSS JOIN overlap_check) q
UNION ALL
SELECT 'classified' AS test, (attendance->>'state'='observed' AND attendance->>'justifiedAbsences'='1' AND attendance->>'unjustifiedAbsences'='1' AND attendance->>'justifiedMinutes'='60' AND attendance->>'unjustifiedMinutes'='90' AND attendance->>'lateMinutes'='12' AND attendance->>'present'='1') IS TRUE AS passed FROM (WITH session_rows(id,session_date,starts_at,ends_at,session_status,linked,mark,minutes_late,justification) AS (VALUES (1,DATE '2026-12-01',TIME '08:00',TIME '09:00','closed',true,'absent',0,'approved'),(2,DATE '2026-12-01',TIME '09:00',TIME '10:30','closed',true,'absent',0,'rejected'),(3,DATE '2026-12-01',TIME '10:30',TIME '11:00','closed',true,'late',12,NULL::text),(4,DATE '2026-12-01',TIME '11:00',TIME '12:00','closed',true,'present',0,NULL::text))
, marked AS (
 SELECT *, floor(extract(epoch FROM (ends_at-starts_at))/60)::integer AS duration_minutes
 FROM session_rows
 WHERE session_status='closed' AND linked AND starts_at IS NOT NULL AND ends_at>starts_at
), valid AS (
 SELECT * FROM marked WHERE duration_minutes>0 AND mark IN ('present','absent','late')
 AND (mark<>'late' OR (minutes_late>0 AND minutes_late<=duration_minutes))
), totals AS (
 SELECT count(*) FILTER (WHERE session_status='closed') AS closed_count,
 count(*) FILTER (WHERE session_status IN ('open','draft')) AS unfinished_count,
 count(*) FILTER (WHERE session_status='cancelled') AS cancelled_count,
 count(*) FILTER (WHERE session_status<>'cancelled' AND NOT linked) AS unlinked_count
 FROM session_rows
), measured AS (
 SELECT count(*) AS observed_count,
 count(*) FILTER (WHERE mark='present') AS present_count,
 count(*) FILTER (WHERE mark='absent' AND justification='approved') AS justified_count,
 count(*) FILTER (WHERE mark='absent' AND justification='pending') AS pending_count,
 count(*) FILTER (WHERE mark='absent' AND (justification IS NULL OR justification='rejected')) AS unjustified_count,
 count(*) FILTER (WHERE mark='late') AS late_count,
 count(*) FILTER (WHERE mark='late' AND justification='pending') AS pending_late_count,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND justification='approved'),0) AS justified_minutes,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND (justification IS NULL OR justification='rejected')),0) AS unjustified_minutes,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND justification='pending'),0) AS pending_minutes,
 COALESCE(sum(minutes_late) FILTER (WHERE mark='late'),0) AS late_minutes
 FROM valid
), overlap_check AS (
 SELECT EXISTS(SELECT 1 FROM valid a JOIN valid b ON a.id<b.id AND a.session_date=b.session_date
 AND a.starts_at<b.ends_at AND b.starts_at<a.ends_at) AS overlapping
)
SELECT jsonb_build_object(
 'state',CASE WHEN closed_count+unfinished_count=0 THEN 'no_sessions'
 WHEN observed_count<>closed_count OR unfinished_count>0 OR unlinked_count>0 OR pending_count+pending_late_count>0 OR overlapping THEN 'partial'
 ELSE 'observed' END,
 'closedSessions',closed_count,'unfinishedSessions',unfinished_count,'cancelledSessions',cancelled_count,
 'observedSessions',observed_count,'unusableClosedSessions',closed_count-observed_count,'unlinkedSessions',unlinked_count,'overlap',overlapping,
 'present',CASE WHEN observed_count>0 THEN present_count END,
 'justifiedAbsences',CASE WHEN observed_count>0 THEN justified_count END,
 'unjustifiedAbsences',CASE WHEN observed_count>0 THEN unjustified_count END,
 'pendingAbsences',CASE WHEN observed_count>0 THEN pending_count END,
 'late',CASE WHEN observed_count>0 THEN late_count END,
 'pendingLateJustifications',CASE WHEN observed_count>0 THEN pending_late_count END,
 'justifiedMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN justified_minutes END,
 'unjustifiedMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN unjustified_minutes END,
 'pendingMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN pending_minutes END,
 'lateMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN late_minutes END
) AS attendance FROM totals CROSS JOIN measured CROSS JOIN overlap_check) q
UNION ALL
SELECT 'pending_missing_open' AS test, (attendance->>'state'='partial' AND attendance->>'pendingAbsences'='1' AND attendance->>'unjustifiedAbsences'='0' AND attendance->>'unusableClosedSessions'='2' AND attendance->>'unlinkedSessions'='1' AND attendance->>'cancelledSessions'='1' AND attendance->>'observedSessions'='1') IS TRUE AS passed FROM (WITH session_rows(id,session_date,starts_at,ends_at,session_status,linked,mark,minutes_late,justification) AS (VALUES (1,DATE '2026-12-01',TIME '08:00',TIME '09:00','closed',true,'absent',0,'pending'),(2,DATE '2026-12-01',TIME '09:00',TIME '10:00','closed',true,NULL::text,NULL::integer,NULL::text),(3,DATE '2026-12-01',TIME '10:00',TIME '11:00','open',true,'present',0,NULL::text),(4,DATE '2026-12-01',TIME '11:00',TIME '12:00','cancelled',true,'absent',0,NULL::text),(5,DATE '2026-12-01',TIME '12:00',TIME '13:00','closed',false,'absent',0,NULL::text))
, marked AS (
 SELECT *, floor(extract(epoch FROM (ends_at-starts_at))/60)::integer AS duration_minutes
 FROM session_rows
 WHERE session_status='closed' AND linked AND starts_at IS NOT NULL AND ends_at>starts_at
), valid AS (
 SELECT * FROM marked WHERE duration_minutes>0 AND mark IN ('present','absent','late')
 AND (mark<>'late' OR (minutes_late>0 AND minutes_late<=duration_minutes))
), totals AS (
 SELECT count(*) FILTER (WHERE session_status='closed') AS closed_count,
 count(*) FILTER (WHERE session_status IN ('open','draft')) AS unfinished_count,
 count(*) FILTER (WHERE session_status='cancelled') AS cancelled_count,
 count(*) FILTER (WHERE session_status<>'cancelled' AND NOT linked) AS unlinked_count
 FROM session_rows
), measured AS (
 SELECT count(*) AS observed_count,
 count(*) FILTER (WHERE mark='present') AS present_count,
 count(*) FILTER (WHERE mark='absent' AND justification='approved') AS justified_count,
 count(*) FILTER (WHERE mark='absent' AND justification='pending') AS pending_count,
 count(*) FILTER (WHERE mark='absent' AND (justification IS NULL OR justification='rejected')) AS unjustified_count,
 count(*) FILTER (WHERE mark='late') AS late_count,
 count(*) FILTER (WHERE mark='late' AND justification='pending') AS pending_late_count,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND justification='approved'),0) AS justified_minutes,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND (justification IS NULL OR justification='rejected')),0) AS unjustified_minutes,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND justification='pending'),0) AS pending_minutes,
 COALESCE(sum(minutes_late) FILTER (WHERE mark='late'),0) AS late_minutes
 FROM valid
), overlap_check AS (
 SELECT EXISTS(SELECT 1 FROM valid a JOIN valid b ON a.id<b.id AND a.session_date=b.session_date
 AND a.starts_at<b.ends_at AND b.starts_at<a.ends_at) AS overlapping
)
SELECT jsonb_build_object(
 'state',CASE WHEN closed_count+unfinished_count=0 THEN 'no_sessions'
 WHEN observed_count<>closed_count OR unfinished_count>0 OR unlinked_count>0 OR pending_count+pending_late_count>0 OR overlapping THEN 'partial'
 ELSE 'observed' END,
 'closedSessions',closed_count,'unfinishedSessions',unfinished_count,'cancelledSessions',cancelled_count,
 'observedSessions',observed_count,'unusableClosedSessions',closed_count-observed_count,'unlinkedSessions',unlinked_count,'overlap',overlapping,
 'present',CASE WHEN observed_count>0 THEN present_count END,
 'justifiedAbsences',CASE WHEN observed_count>0 THEN justified_count END,
 'unjustifiedAbsences',CASE WHEN observed_count>0 THEN unjustified_count END,
 'pendingAbsences',CASE WHEN observed_count>0 THEN pending_count END,
 'late',CASE WHEN observed_count>0 THEN late_count END,
 'pendingLateJustifications',CASE WHEN observed_count>0 THEN pending_late_count END,
 'justifiedMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN justified_minutes END,
 'unjustifiedMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN unjustified_minutes END,
 'pendingMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN pending_minutes END,
 'lateMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN late_minutes END
) AS attendance FROM totals CROSS JOIN measured CROSS JOIN overlap_check) q
UNION ALL
SELECT 'overlap' AS test, (attendance->>'state'='partial' AND attendance->>'overlap'='true' AND attendance->'justifiedMinutes'='null'::jsonb AND attendance->'unjustifiedMinutes'='null'::jsonb) IS TRUE AS passed FROM (WITH session_rows(id,session_date,starts_at,ends_at,session_status,linked,mark,minutes_late,justification) AS (VALUES (1,DATE '2026-12-01',TIME '08:00',TIME '10:00','closed',true,'absent',0,'approved'),(2,DATE '2026-12-01',TIME '09:00',TIME '11:00','closed',true,'absent',0,NULL::text))
, marked AS (
 SELECT *, floor(extract(epoch FROM (ends_at-starts_at))/60)::integer AS duration_minutes
 FROM session_rows
 WHERE session_status='closed' AND linked AND starts_at IS NOT NULL AND ends_at>starts_at
), valid AS (
 SELECT * FROM marked WHERE duration_minutes>0 AND mark IN ('present','absent','late')
 AND (mark<>'late' OR (minutes_late>0 AND minutes_late<=duration_minutes))
), totals AS (
 SELECT count(*) FILTER (WHERE session_status='closed') AS closed_count,
 count(*) FILTER (WHERE session_status IN ('open','draft')) AS unfinished_count,
 count(*) FILTER (WHERE session_status='cancelled') AS cancelled_count,
 count(*) FILTER (WHERE session_status<>'cancelled' AND NOT linked) AS unlinked_count
 FROM session_rows
), measured AS (
 SELECT count(*) AS observed_count,
 count(*) FILTER (WHERE mark='present') AS present_count,
 count(*) FILTER (WHERE mark='absent' AND justification='approved') AS justified_count,
 count(*) FILTER (WHERE mark='absent' AND justification='pending') AS pending_count,
 count(*) FILTER (WHERE mark='absent' AND (justification IS NULL OR justification='rejected')) AS unjustified_count,
 count(*) FILTER (WHERE mark='late') AS late_count,
 count(*) FILTER (WHERE mark='late' AND justification='pending') AS pending_late_count,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND justification='approved'),0) AS justified_minutes,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND (justification IS NULL OR justification='rejected')),0) AS unjustified_minutes,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND justification='pending'),0) AS pending_minutes,
 COALESCE(sum(minutes_late) FILTER (WHERE mark='late'),0) AS late_minutes
 FROM valid
), overlap_check AS (
 SELECT EXISTS(SELECT 1 FROM valid a JOIN valid b ON a.id<b.id AND a.session_date=b.session_date
 AND a.starts_at<b.ends_at AND b.starts_at<a.ends_at) AS overlapping
)
SELECT jsonb_build_object(
 'state',CASE WHEN closed_count+unfinished_count=0 THEN 'no_sessions'
 WHEN observed_count<>closed_count OR unfinished_count>0 OR unlinked_count>0 OR pending_count+pending_late_count>0 OR overlapping THEN 'partial'
 ELSE 'observed' END,
 'closedSessions',closed_count,'unfinishedSessions',unfinished_count,'cancelledSessions',cancelled_count,
 'observedSessions',observed_count,'unusableClosedSessions',closed_count-observed_count,'unlinkedSessions',unlinked_count,'overlap',overlapping,
 'present',CASE WHEN observed_count>0 THEN present_count END,
 'justifiedAbsences',CASE WHEN observed_count>0 THEN justified_count END,
 'unjustifiedAbsences',CASE WHEN observed_count>0 THEN unjustified_count END,
 'pendingAbsences',CASE WHEN observed_count>0 THEN pending_count END,
 'late',CASE WHEN observed_count>0 THEN late_count END,
 'pendingLateJustifications',CASE WHEN observed_count>0 THEN pending_late_count END,
 'justifiedMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN justified_minutes END,
 'unjustifiedMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN unjustified_minutes END,
 'pendingMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN pending_minutes END,
 'lateMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN late_minutes END
) AS attendance FROM totals CROSS JOIN measured CROSS JOIN overlap_check) q
UNION ALL
SELECT 'genuine_zero' AS test, (attendance->>'state'='observed' AND attendance->>'justifiedAbsences'='0' AND attendance->>'unjustifiedAbsences'='0' AND attendance->>'late'='0') IS TRUE AS passed FROM (WITH session_rows(id,session_date,starts_at,ends_at,session_status,linked,mark,minutes_late,justification) AS (VALUES (1,DATE '2026-12-01',TIME '08:00',TIME '09:00','closed',true,'present',0,NULL::text))
, marked AS (
 SELECT *, floor(extract(epoch FROM (ends_at-starts_at))/60)::integer AS duration_minutes
 FROM session_rows
 WHERE session_status='closed' AND linked AND starts_at IS NOT NULL AND ends_at>starts_at
), valid AS (
 SELECT * FROM marked WHERE duration_minutes>0 AND mark IN ('present','absent','late')
 AND (mark<>'late' OR (minutes_late>0 AND minutes_late<=duration_minutes))
), totals AS (
 SELECT count(*) FILTER (WHERE session_status='closed') AS closed_count,
 count(*) FILTER (WHERE session_status IN ('open','draft')) AS unfinished_count,
 count(*) FILTER (WHERE session_status='cancelled') AS cancelled_count,
 count(*) FILTER (WHERE session_status<>'cancelled' AND NOT linked) AS unlinked_count
 FROM session_rows
), measured AS (
 SELECT count(*) AS observed_count,
 count(*) FILTER (WHERE mark='present') AS present_count,
 count(*) FILTER (WHERE mark='absent' AND justification='approved') AS justified_count,
 count(*) FILTER (WHERE mark='absent' AND justification='pending') AS pending_count,
 count(*) FILTER (WHERE mark='absent' AND (justification IS NULL OR justification='rejected')) AS unjustified_count,
 count(*) FILTER (WHERE mark='late') AS late_count,
 count(*) FILTER (WHERE mark='late' AND justification='pending') AS pending_late_count,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND justification='approved'),0) AS justified_minutes,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND (justification IS NULL OR justification='rejected')),0) AS unjustified_minutes,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND justification='pending'),0) AS pending_minutes,
 COALESCE(sum(minutes_late) FILTER (WHERE mark='late'),0) AS late_minutes
 FROM valid
), overlap_check AS (
 SELECT EXISTS(SELECT 1 FROM valid a JOIN valid b ON a.id<b.id AND a.session_date=b.session_date
 AND a.starts_at<b.ends_at AND b.starts_at<a.ends_at) AS overlapping
)
SELECT jsonb_build_object(
 'state',CASE WHEN closed_count+unfinished_count=0 THEN 'no_sessions'
 WHEN observed_count<>closed_count OR unfinished_count>0 OR unlinked_count>0 OR pending_count+pending_late_count>0 OR overlapping THEN 'partial'
 ELSE 'observed' END,
 'closedSessions',closed_count,'unfinishedSessions',unfinished_count,'cancelledSessions',cancelled_count,
 'observedSessions',observed_count,'unusableClosedSessions',closed_count-observed_count,'unlinkedSessions',unlinked_count,'overlap',overlapping,
 'present',CASE WHEN observed_count>0 THEN present_count END,
 'justifiedAbsences',CASE WHEN observed_count>0 THEN justified_count END,
 'unjustifiedAbsences',CASE WHEN observed_count>0 THEN unjustified_count END,
 'pendingAbsences',CASE WHEN observed_count>0 THEN pending_count END,
 'late',CASE WHEN observed_count>0 THEN late_count END,
 'pendingLateJustifications',CASE WHEN observed_count>0 THEN pending_late_count END,
 'justifiedMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN justified_minutes END,
 'unjustifiedMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN unjustified_minutes END,
 'pendingMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN pending_minutes END,
 'lateMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN late_minutes END
) AS attendance FROM totals CROSS JOIN measured CROSS JOIN overlap_check) q
UNION ALL
SELECT 'invalid_late' AS test, (attendance->>'state'='partial' AND attendance->>'unusableClosedSessions'='1' AND attendance->'late'='null'::jsonb) IS TRUE AS passed FROM (WITH session_rows(id,session_date,starts_at,ends_at,session_status,linked,mark,minutes_late,justification) AS (VALUES (1,DATE '2026-12-01',TIME '08:00',TIME '09:00','closed',true,'late',61,NULL::text))
, marked AS (
 SELECT *, floor(extract(epoch FROM (ends_at-starts_at))/60)::integer AS duration_minutes
 FROM session_rows
 WHERE session_status='closed' AND linked AND starts_at IS NOT NULL AND ends_at>starts_at
), valid AS (
 SELECT * FROM marked WHERE duration_minutes>0 AND mark IN ('present','absent','late')
 AND (mark<>'late' OR (minutes_late>0 AND minutes_late<=duration_minutes))
), totals AS (
 SELECT count(*) FILTER (WHERE session_status='closed') AS closed_count,
 count(*) FILTER (WHERE session_status IN ('open','draft')) AS unfinished_count,
 count(*) FILTER (WHERE session_status='cancelled') AS cancelled_count,
 count(*) FILTER (WHERE session_status<>'cancelled' AND NOT linked) AS unlinked_count
 FROM session_rows
), measured AS (
 SELECT count(*) AS observed_count,
 count(*) FILTER (WHERE mark='present') AS present_count,
 count(*) FILTER (WHERE mark='absent' AND justification='approved') AS justified_count,
 count(*) FILTER (WHERE mark='absent' AND justification='pending') AS pending_count,
 count(*) FILTER (WHERE mark='absent' AND (justification IS NULL OR justification='rejected')) AS unjustified_count,
 count(*) FILTER (WHERE mark='late') AS late_count,
 count(*) FILTER (WHERE mark='late' AND justification='pending') AS pending_late_count,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND justification='approved'),0) AS justified_minutes,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND (justification IS NULL OR justification='rejected')),0) AS unjustified_minutes,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND justification='pending'),0) AS pending_minutes,
 COALESCE(sum(minutes_late) FILTER (WHERE mark='late'),0) AS late_minutes
 FROM valid
), overlap_check AS (
 SELECT EXISTS(SELECT 1 FROM valid a JOIN valid b ON a.id<b.id AND a.session_date=b.session_date
 AND a.starts_at<b.ends_at AND b.starts_at<a.ends_at) AS overlapping
)
SELECT jsonb_build_object(
 'state',CASE WHEN closed_count+unfinished_count=0 THEN 'no_sessions'
 WHEN observed_count<>closed_count OR unfinished_count>0 OR unlinked_count>0 OR pending_count+pending_late_count>0 OR overlapping THEN 'partial'
 ELSE 'observed' END,
 'closedSessions',closed_count,'unfinishedSessions',unfinished_count,'cancelledSessions',cancelled_count,
 'observedSessions',observed_count,'unusableClosedSessions',closed_count-observed_count,'unlinkedSessions',unlinked_count,'overlap',overlapping,
 'present',CASE WHEN observed_count>0 THEN present_count END,
 'justifiedAbsences',CASE WHEN observed_count>0 THEN justified_count END,
 'unjustifiedAbsences',CASE WHEN observed_count>0 THEN unjustified_count END,
 'pendingAbsences',CASE WHEN observed_count>0 THEN pending_count END,
 'late',CASE WHEN observed_count>0 THEN late_count END,
 'pendingLateJustifications',CASE WHEN observed_count>0 THEN pending_late_count END,
 'justifiedMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN justified_minutes END,
 'unjustifiedMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN unjustified_minutes END,
 'pendingMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN pending_minutes END,
 'lateMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN late_minutes END
) AS attendance FROM totals CROSS JOIN measured CROSS JOIN overlap_check) q;
