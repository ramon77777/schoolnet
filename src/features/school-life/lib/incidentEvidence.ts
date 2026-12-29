import { safePedagogicalFileName } from "../../../lib/pedagogicalFiles/reference.ts";

export const EVIDENCE_BUCKET = "schoolnet-incident-evidence";
export const MAX_EVIDENCE_BYTES = 5 * 1024 * 1024;
export const MIME_TYPES = ["application/pdf", "image/jpeg", "image/png"] as const;
export type EvidenceMime = typeof MIME_TYPES[number];
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export function isEvidencePath(id: string, path: string | null): path is string {
  return UUID.test(id) && path === "evidence/" + id;
}
export function assertEvidenceFile(file: Pick<File, "name" | "size" | "type">) {
  const label = file.name.trim();
  if (file.size < 1 || file.size > MAX_EVIDENCE_BYTES) throw new Error("Le fichier doit peser 5 Mio maximum.");
  if (!MIME_TYPES.includes(file.type as EvidenceMime)) throw new Error("Formats autorisés : PDF, JPEG et PNG.");
  if (!label || [...label].length > 120 || [...label].some(c => c === "/" || c === "\\" || c.charCodeAt(0) < 32 || (c.charCodeAt(0) >= 127 && c.charCodeAt(0) <= 159))) throw new Error("Nom de fichier invalide (120 caractères maximum).");
}
export async function encodeEvidence(file: File) {
  assertEvidenceFile(file);
  const bytes = new Uint8Array(await file.arrayBuffer());
  let binary = "";
  for (let at = 0; at < bytes.length; at += 32768) binary += String.fromCharCode(...bytes.subarray(at, at + 32768));
  return btoa(binary);
}
export function evidenceDownloadName(label: string, mime: EvidenceMime) {
  const extension = mime === "application/pdf" ? ".pdf" : mime === "image/png" ? ".png" : ".jpg";
  const name = safePedagogicalFileName(label).replace(/\.[a-z0-9]+$/i, "");
  return (name.replace(/^\.+/, "").slice(0, 110) || "document") + extension;
}
// Reprise du modèle S4-F : blob local, téléchargement uniquement, révocation rapide.
export function saveEvidenceBlob(blob: Blob, label: string, mime: EvidenceMime) {
  const url = URL.createObjectURL(new Blob([blob], { type: "application/octet-stream" }));
  const a = document.createElement("a");
  a.href = url;
  a.download = evidenceDownloadName(label, mime);
  a.rel = "noopener noreferrer";
  document.body.appendChild(a);
  try { a.click(); } finally {
    a.remove();
    window.setTimeout(() => URL.revokeObjectURL(url), 1500);
  }
}
