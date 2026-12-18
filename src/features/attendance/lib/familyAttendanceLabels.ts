// Display metadata only. Never infer a current class from a past attendance row.
type RowLabel = { className: string; courseTitle: string | null };
type FamilyLabels = {
  classes: ReadonlyMap<string, string>;
  records: ReadonlyMap<string, RowLabel>;
  unavailable: boolean;
};
type FetchBatch = (ids: string[]) => PromiseLike<{ data: unknown; error: unknown }>;
const batchSize = 200;

function object(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function present(value: unknown): value is string {
  return typeof value === "string" && value.trim().length > 0;
}

function unavailable(): FamilyLabels {
  return { classes: new Map(), records: new Map(), unavailable: true };
}

export async function loadFamilyLabels(
  ids: readonly string[],
  fetchBatch: FetchBatch,
): Promise<FamilyLabels> {
  const recordIds = [...new Set(ids.filter(present))];
  const records = new Map<string, RowLabel>();
  const classes = new Map<string, string>();
  try {
    // An empty batch requests just the current assignments, even before first roll call.
    for (let i = 0; i < Math.max(recordIds.length, 1); i += batchSize) {
      const batch = recordIds.slice(i, i + batchSize);
      const { data, error } = await fetchBatch(batch);
      if (error || !object(data) || !Array.isArray(data.classes) || !Array.isArray(data.records)) {
        return unavailable();
      }

      const current = new Map<string, Set<string>>();
      for (const row of data.classes) {
        if (!object(row) || !present(row.studentId) || !present(row.className)) return unavailable();
        const names = current.get(row.studentId) ?? new Set<string>();
        names.add(row.className.trim());
        current.set(row.studentId, names);
      }
      // Discard partial results if the family scope changes between requests.
      if (i > 0 && classes.size !== current.size) return unavailable();
      for (const [studentId, names] of current) {
        const title = [...names].sort().join(" / ");
        if (i > 0 && classes.get(studentId) !== title) return unavailable();
        classes.set(studentId, title);
      }

      const requested = new Set(batch);
      for (const row of data.records) {
        if (!object(row) || !present(row.recordId) || !requested.delete(row.recordId) ||
            !present(row.className) || !(row.courseTitle === null || typeof row.courseTitle === "string")) {
          return unavailable();
        }
        records.set(row.recordId, {
          className: row.className.trim(),
          courseTitle: row.courseTitle?.trim() || null,
        });
      }
    }
    return { classes, records, unavailable: false };
  } catch {
    // Attendance and justifications must remain available during an RPC outage.
    return unavailable();
  }
}

export function attendanceRowLabel(
  labels: FamilyLabels, recordId: string, legacyClass?: string | null, legacyCourse?: string | null,
): RowLabel {
  // A null official title is intentional. Do not fill it from another course link.
  return labels.records.get(recordId) ?? {
    className: legacyClass?.trim() || "Classe",
    courseTitle: legacyCourse?.trim() || null,
  };
}
