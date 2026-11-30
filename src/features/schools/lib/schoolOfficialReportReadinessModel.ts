/** SCHOOLNET V8 / S4-D.2 — bulletin V2 : préparation, jamais publication.
 * Contrat server-side agrégé : aucun nom, note, classement, ni élève individuel.
 */
export type OfficialReportScope = {
  schoolId: string;
  schoolYearId: string;
  classId: string;
  periodId: string;
};
export type OfficialReportReadiness = OfficialReportScope & {
  previewOnly: true;
  state: "not_configured" | "preview";
  expectedSubjects: number;
  studentCount: number;
  readyCount: number;
  incompleteCount: number;
  notConfiguredCount: number;
  canGenerate: false;
  canPublish: false;
};
const id = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const fields = ["schoolId", "schoolYearId", "classId", "periodId",
  "previewOnly", "state", "expectedSubjects", "studentCount", "readyCount",
  "incompleteCount", "notConfiguredCount", "canGenerate", "canPublish"];
function object(v: unknown): v is Record<string, unknown> {
  return v !== null && typeof v === "object" && !Array.isArray(v);
}
function natural(v: unknown, max: number): v is number {
  return typeof v === "number" && Number.isSafeInteger(v) && v >= 0 && v <= max;
}
export function validOfficialReportScope(scope: OfficialReportScope): boolean {
  return Object.values(scope).every(value => typeof value === "string" && id.test(value));
}
export function isOfficialReportReadiness(
  value: unknown, scope: OfficialReportScope,
): value is OfficialReportReadiness {
  if (!object(value) || !validOfficialReportScope(scope) ||
      Object.keys(value).length !== fields.length ||
      !fields.every(key => Object.prototype.hasOwnProperty.call(value, key)) ||
      !([ "schoolId", "schoolYearId", "classId", "periodId" ] as const)
        .every(key => value[key] === scope[key]) ||
      value.previewOnly !== true || value.canGenerate !== false ||
      value.canPublish !== false ||
      (value.state !== "preview" && value.state !== "not_configured") ||
      !natural(value.expectedSubjects, 60) ||
      !natural(value.studentCount, 250) ||
      !natural(value.readyCount, 250) ||
      !natural(value.incompleteCount, 250) ||
      !natural(value.notConfiguredCount, 250)) return false;
  if (value.readyCount + value.incompleteCount + value.notConfiguredCount !==
      value.studentCount) return false;
  if (value.state === "not_configured")
    return value.studentCount === 0 && value.readyCount === 0 &&
      value.incompleteCount === 0 && value.notConfiguredCount === 0;
  return value.expectedSubjects > 0;
}
/** An intermediate preview is NEVER an authorization to generate/publish. */
export function reportReadinessLabel(result: OfficialReportReadiness): string {
  if (result.state === "not_configured")
    return "Programme officiel à configurer ou à approuver";
  if (result.studentCount === 0)
    return "Aucun élève actif pour la période";
  if (result.notConfiguredCount > 0)
    return "Des matières ou coefficients restent non configurés";
  if (result.incompleteCount > 0)
    return "Des évaluations ou affectations restent incomplètes";
  return "Calculs complets — validation du bulletin encore requise";
}
