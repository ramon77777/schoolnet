import { lazy, Suspense } from "react";
import { Navigate } from "react-router-dom";
import {
  isS4D3LLocalLab,
  isS4D3LLabRequested,
} from "@/features/official-documents/lib/schoolBulletinLocalLabGuard";

// Reuse the previously tested S4-D.3l component: no duplicate approval engine.
// Only lazy-load when the exact disposable localhost Supabase guard is satisfied.
const SchoolBulletinLocalLab = lazy(() =>
  import("@/features/official-documents/pages/SchoolBulletinLocalLab")
);

export default function LocalSchoolBulletinApprovalLab() {
  const permitted = typeof window !== "undefined" && isS4D3LLocalLab({
    dev: import.meta.env.DEV,
    explicitLabOptIn: import.meta.env.VITE_SCHOOLNET_S4D3L_LAB,
    locationHostname: window.location.hostname,
    supabaseUrl: String(import.meta.env.VITE_SUPABASE_URL ?? ""),
  }) && isS4D3LLabRequested(import.meta.env.DEV, window.location.search);

  // Fail closed on the hosted app, on the ordinary localhost real SCHOOLNET,
  // and whenever the explicit lab query parameter is absent.
  if (!permitted) return <Navigate to="/app/school/report-readiness" replace />;

  return <Suspense fallback={<p role="status">Chargement du laboratoire local isolé…</p>}>
    <SchoolBulletinLocalLab />
  </Suspense>;
}
