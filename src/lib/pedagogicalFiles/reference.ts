export type FileKind = "homework" | "instruction" | "resource";
const buckets = {
  homework: "homework-submissions",
  instruction: "assessment-instructions",
  resource: "course-resources",
} as const;
export type FileReference = { type: "managed"; bucket: typeof buckets[FileKind]; path: string }
  | { type: "external"; url: string } | { type: "invalid" };

// Existing values stay canonical storage references, never signed URLs.
// A managed reference is never rendered as an href or requested without auth.
export function classifyPedagogicalReference(
  kind: FileKind, reference: string, projectUrl: string,
): FileReference {
  let url: URL;
  let project: URL;
  try { url = new URL(reference); project = new URL(projectUrl); }
  catch { return { type: "invalid" }; }
  if (url.username || url.password || !["https:", "http:"].includes(url.protocol)) return { type: "invalid" };
  const bucket = buckets[kind];
  const prefix = project.origin + "/storage/v1/object/public/" + bucket + "/";
  if (reference.startsWith(prefix) && url.origin === project.origin) {
    if (url.search || url.hash) return { type: "invalid" };
    const raw = reference.slice(prefix.length).split("/");
    let segments: string[];
    try { segments = raw.map(segment => decodeURIComponent(segment)); }
    catch { return { type: "invalid" }; }
    if (!segments.length || segments.some(s => !s || s === "." || s === ".." || !/^[A-Za-z0-9_.() -]+$/.test(s))) {
      return { type: "invalid" };
    }
    return { type: "managed", bucket, path: segments.join("/") };
  }
  // Prevent fallback to public URLs for any protected SchoolNet storage bucket.
  // Other legitimate course links, including public library URLs, stay external.
  let decodedPath: string;
  try { decodedPath = decodeURIComponent(url.pathname); }
  catch { return { type: "invalid" }; }
  if (decodedPath.includes("/storage/v1/object/") &&
      Object.values(buckets).some(name => decodedPath.includes("/" + name + "/"))) {
    return { type: "invalid" };
  }
  if (kind === "resource" && url.protocol === "https:") return { type: "external", url: url.href };
  return { type: "invalid" };
}
export function safePedagogicalFileName(name: string): string {
  const sanitized = name.replace(/[^\w.\-() ]+/g, "_").trim();
  return sanitized && sanitized !== "." && sanitized !== ".." ? sanitized : "document";
}
export async function readManagedPedagogicalFile(
  reference: FileReference, download: (bucket: string, path: string) => Promise<Blob>,
): Promise<Blob> {
  if (reference.type !== "managed") throw new Error("Référence de fichier invalide.");
  // The POST gateway rechecks current JWT session and permissions before returning bytes.
  // No signed URL, no service-role key, no public fallback.
  return download(reference.bucket, reference.path);
}
