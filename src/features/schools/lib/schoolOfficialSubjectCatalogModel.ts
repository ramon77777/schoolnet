/** SCHOOLNET V8/S4-C.3-C — teacher-independent official curriculum options.
 * The academic subject repository is GLOBAL; choosing the subset is a separate
 * school/class/period decision by the duly authorized school administrator.
 * No public-site taxonomy and no teacher assignment is an authoritative programme.
 */
export type OfficialCatalogClass = {
  id: string; name: string; schoolYearId: string;
};
export type OfficialCatalogSubject = {
  id: string; code: string; name: string;
};
export type OfficialSubjectCatalog = {
  schoolId: string; classes: OfficialCatalogClass[]; subjects: OfficialCatalogSubject[];
};
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const isRecord = (v: unknown): v is Record<string, unknown> =>
  typeof v === "object" && v !== null && !Array.isArray(v);
const isText = (v: unknown): v is string =>
  typeof v === "string" && v.trim().length > 0 && v.length <= 300;

export function isOfficialSubjectCatalog(
  value: unknown, expectedSchoolId: string,
): value is OfficialSubjectCatalog {
  if (!uuid.test(expectedSchoolId) || !isRecord(value) ||
      Object.keys(value).sort().join("|") !== "classes|schoolId|subjects" ||
      value.schoolId !== expectedSchoolId ||
      !Array.isArray(value.classes) || value.classes.length > 300 ||
      !Array.isArray(value.subjects) || value.subjects.length > 150) return false;
  const classes = new Set<string>();
  for (const entry of value.classes) {
    if (!isRecord(entry) || Object.keys(entry).sort().join("|") !== "id|name|schoolYearId" ||
        typeof entry.id !== "string" || !uuid.test(entry.id) ||
        typeof entry.schoolYearId !== "string" || !uuid.test(entry.schoolYearId) ||
        !isText(entry.name) || classes.has(entry.id)) return false;
    classes.add(entry.id);
  }
  const ids = new Set<string>(), codes = new Set<string>();
  for (const entry of value.subjects) {
    if (!isRecord(entry) || Object.keys(entry).sort().join("|") !== "code|id|name" ||
        typeof entry.id !== "string" || !uuid.test(entry.id) ||
        !isText(entry.name) || !isText(entry.code) ||
        ids.has(entry.id) || codes.has(String(entry.code).toLowerCase())) return false;
    ids.add(entry.id); codes.add(String(entry.code).toLowerCase());
  }
  return true;
}

export function officialClassesForYear(catalog: OfficialSubjectCatalog, yearId: string) {
  return catalog.classes.filter((c) => c.schoolYearId === yearId)
    .sort((a, b) => a.name.localeCompare(b.name, "fr"));
}

export function officialSubjectOptions(
  catalog: OfficialSubjectCatalog,
  classId: string,
  assignedSubjects: readonly { classId: string; subjectId: string }[],
) {
  if (!catalog.classes.some((item) => item.id === classId)) return [];
  const assigned = new Set(assignedSubjects.filter((item) => item.classId === classId)
    .map((item) => item.subjectId));
  return catalog.subjects.map((subject) => ({
    subjectId: subject.id, subjectName: subject.name, subjectCode: subject.code,
    teacherAssigned: assigned.has(subject.id),
  }));
}
