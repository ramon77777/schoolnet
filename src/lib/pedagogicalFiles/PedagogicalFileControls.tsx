import { useEffect, useRef, useState } from "react";
import { supabase } from "@/lib/supabaseClient";
import { useAuth } from "@/lib/auth/AuthProvider";
import {
  classifyPedagogicalReference, readManagedPedagogicalFile, safePedagogicalFileName, type FileKind,
} from "./reference";

type Props = {
  kind: FileKind;
  reference: string;
  name?: string | null;
  title?: string;
  openLabel?: string;
  primaryClass?: string;
  showDownload?: boolean;
  previewHeight?: number;
};

export function PedagogicalFileControls({
  kind, reference, name, title = "Document pédagogique", openLabel = "Ouvrir",
  primaryClass = "sn-btn-primary sn-press", showDownload = true, previewHeight = 700,
}: Props) {
  const { user } = useAuth();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [previewState, setPreview] = useState<{url: string; reference: string; actor: string} | null>(null);
  const preview = previewState?.reference === reference && previewState.actor === user?.id ? previewState.url : null;
  const previewRef = useRef<string | null>(null);
  const sequence = useRef(0);
  const pending = useRef(false);
  const resolved = classifyPedagogicalReference(kind, reference, import.meta.env.VITE_SUPABASE_URL ?? "");

  useEffect(() => {
    const invalidateRequests = () => { sequence.current += 1; };
    invalidateRequests();
    pending.current = false;
    setBusy(false);
    setError("");
    setPreview(null);
    return () => {
      invalidateRequests();
      if (previewRef.current) URL.revokeObjectURL(previewRef.current);
      previewRef.current = null;
    };
  }, [reference, kind, user?.id]);

  function clearPreview() {
    if (previewRef.current) URL.revokeObjectURL(previewRef.current);
    previewRef.current = null;
    setPreview(null);
  }

  async function open(downloadOnly: boolean) {
    if (pending.current) return;
    if (resolved.type === "external") {
      window.open(resolved.url, "_blank", "noopener,noreferrer");
      return;
    }
    if (!user || resolved.type !== "managed") {
      setError("Ce fichier n’est pas disponible pour votre compte.");
      return;
    }
    pending.current = true;
    const request = ++sequence.current;
    setBusy(true);
    setError("");
    clearPreview();
    try {
      const blob = await readManagedPedagogicalFile(resolved, async (bucket, path) => {
        const { data, error: gatewayError } = await supabase.functions.invoke<Blob>("schoolnet-pedagogical-file", {
          method: "POST", body: { bucket, path },
        });
        if (gatewayError || !(data instanceof Blob)) throw new Error("Fichier indisponible.");
        return data;
      });
      if (request !== sequence.current) return;
      // Never render arbitrary HTML/SVG in a same-origin object URL.
      const rawHeader = await blob.slice(0, 5).text();
      if (request !== sequence.current) return;
      const filename = safePedagogicalFileName(name || resolved.path.slice(resolved.path.lastIndexOf("/") + 1) || "document");
      if (!downloadOnly && rawHeader === "%PDF-") {
        const pdfUrl = URL.createObjectURL(new Blob([blob], { type: "application/pdf" }));
        previewRef.current = pdfUrl;
        setPreview({ url: pdfUrl, reference, actor: user.id });
      } else {
        // Force download for non-PDF files. A second click always fetches afresh;
        // previous successful downloads cannot be recalled from a recipient.
        const objectUrl = URL.createObjectURL(new Blob([blob], { type: "application/octet-stream" }));
        const anchor = document.createElement("a");
        anchor.href = objectUrl;
        anchor.download = filename;
        anchor.rel = "noopener noreferrer";
        document.body.appendChild(anchor);
        anchor.click();
        anchor.remove();
        window.setTimeout(() => URL.revokeObjectURL(objectUrl), 1500);
      }
    } catch {
      if (request === sequence.current) setError("Accès refusé ou fichier indisponible. Actualisez votre espace.");
    } finally {
      if (request === sequence.current) {
        pending.current = false;
        setBusy(false);
      }
    }
  }

  return (
    <div className="min-w-0 space-y-2">
      <div className="flex flex-wrap gap-2">
        <button type="button" disabled={busy || resolved.type === "invalid"} className={primaryClass}
          onClick={() => void open(false)}>{busy ? "Chargement…" : openLabel}</button>
        {showDownload && resolved.type === "managed" && (
          <button type="button" disabled={busy} className="sn-btn-ghost sn-press" onClick={() => void open(true)}>
            Télécharger
          </button>
        )}
        {preview && (
          <button type="button" className="sn-btn-ghost sn-press" onClick={clearPreview}>Fermer l’aperçu</button>
        )}
      </div>
      {resolved.type === "invalid" && <p className="text-xs text-amber-800">Référence de fichier indisponible.</p>}
      {error && <p role="alert" className="text-sm text-red-700">{error}</p>}
      {preview && <iframe src={preview} title={title} style={{ height: previewHeight }}
        className="w-full rounded-2xl border border-gray-200 bg-white" />}
    </div>
  );
}
