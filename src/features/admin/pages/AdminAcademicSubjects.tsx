import { Navigate } from "react-router-dom";

// Preserve existing bookmarks without a second academic-catalogue management UI.
export default function AdminAcademicSubjects() {
  return <Navigate to="/app/admin/public-site" replace />;
}
