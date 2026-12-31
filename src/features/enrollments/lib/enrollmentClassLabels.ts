// Class metadata only, keyed by the exact annual enrollment (not the student's current class).
type LabelBatch = (ids: string[]) => PromiseLike<{ data: unknown; error: unknown }>;
const BATCH_SIZE = 200;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export async function loadEnrollmentClassLabels(ids: readonly string[], fetchBatch: LabelBatch) {
  const requested = [...new Set(ids.map(id => id.toLowerCase()))];
  const labels = new Map<string, string>();
  try {
    if (requested.some(id => !UUID.test(id))) throw new Error("Identifiant de dossier invalide.");
    for (let i = 0; i < requested.length; i += BATCH_SIZE) {
      const batch = requested.slice(i, i + BATCH_SIZE);
      const outstanding = new Set(batch);
      const { data, error } = await fetchBatch(batch);
      if (error || !Array.isArray(data)) throw new Error("Libellés indisponibles.");
      for (const row of data) {
        if (!row || typeof row !== "object" || typeof row.enrollment_id !== "string"
          || !outstanding.delete(row.enrollment_id.toLowerCase())
          || typeof row.class_name !== "string" || !row.class_name.trim()) {
          throw new Error("Libellé de dossier non conforme.");
        }
        labels.set(row.enrollment_id.toLowerCase(), row.class_name.trim());
      }
    }
    return { labels, unavailable: requested.some(id => !labels.has(id)) };
  } catch {
    // A failed or malformed response must not replace known class names or hide enrollments.
    return { labels: new Map<string, string>(), unavailable: requested.length > 0 };
  }
}
