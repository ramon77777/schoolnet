// A committed write is never retried by this read-only refresh. Preserve the
// confirmed result even if the subsequent view cannot be read.
export async function refreshCommittedRows<Row, Proof>(
  rows: readonly Row[],
  io: { stopped: () => boolean; read: (row: Row) => Promise<Proof | null>; update: (row: Row, proof: Proof | null) => void },
): Promise<number> {
  let unavailable = rows.length;
  for (const row of rows) {
    if (io.stopped()) break;
    let proof: Proof | null = null;
    try { proof = await io.read(row); } catch { /* The write remains confirmed. */ }
    if (io.stopped()) break;
    io.update(row, proof);
    if (proof !== null) unavailable--;
  }
  return unavailable;
}
