#!/usr/bin/env bash
# Candidate CI only. Apply only the reviewed file subset to the fixed production baseline.
set -euo pipefail
test "${CI:-}" = true
test "$(git rev-parse HEAD)" = c2b5bb20f0cf7846277adda61ce1a75b5006fb99
candidate=.lot5d-candidate
test -d "$candidate/.git"
git apply --check "$candidate/release-candidates/lot5d-year-recovery/AdminYearRollover.main.patch"
git apply "$candidate/release-candidates/lot5d-year-recovery/AdminYearRollover.main.patch"
# Only the targeted components/transport; never copy branch-wide source or migrations.
for f in \
 src/features/enrollments/components/YearRecoveryPanel.tsx \
 src/features/enrollments/components/YearRecoveryConfirmation.tsx \
 src/features/enrollments/lib/schoolYearRecovery.ts \
 src/features/enrollments/lib/schoolYearRecoveryApi.ts \
 src/features/enrollments/lib/schoolYearRecoveryTransport.ts \
 src/features/enrollments/lib/schoolYearRecoveryLocal.ts \
 src/features/enrollments/components/AdminEnrollmentDocuments.tsx \
 src/features/enrollments/lib/enrollmentDocumentSafety.ts \
 scripts/lot5d/recovery_browser.mjs \
 scripts/lot5d/recovery_browser_catalog.sql \
 scripts/lot5d/recovery_browser_permissions.sql \
 scripts/lot5d/recovery_session_gateway_postgresql17.sql \
 supabase/proposals/20261217_schoolnet_lot5d_recovery_SANDBOX_ONLY.sql \
 supabase/proposals/20261217_schoolnet_lot5d_recovery_history_SANDBOX_ONLY.sql \
 release-candidates/lot5d-year-recovery/gateway/server.mjs \
 release-candidates/lot5d-year-recovery/vite.recovery.config.ts; do
 mkdir -p "$(dirname "$f")"
 cp "$candidate/$f" "$f"
done
python3 - <<'PY'
from pathlib import Path
p=Path("src/features/admin/pages/AdminYearRollover.tsx")
s=p.read_text()
old='import YearRecoveryPanel from "@/features/enrollments/components/YearRecoveryPanel";'
assert s.count(old)==1
s=s.replace(old,old+'\nimport { localRecoverySubmit } from "@/features/enrollments/lib/schoolYearRecoveryLocal";')
old='<YearRecoveryPanel review={view} refresh={refresh} />'
assert s.count(old)==1
s=s.replace(old,'<YearRecoveryPanel review={view} refresh={refresh} submit={localRecoverySubmit()} />')
p.write_text(s)
PY
# Verify the legacy destructive browser action cannot run from this overlay.
if grep -q '\.from(BUCKET)\.remove' src/features/enrollments/components/AdminEnrollmentDocuments.tsx; then
 echo "Destructive Storage action still present"; exit 1
fi
git diff --check
git status --short
