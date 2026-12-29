import { useCallback, useEffect, useRef, useState, type FormEvent } from "react";
import {
  accessDenied, downloadIncidentEvidence, incidentError, listIncidentEvidence,
  uploadIncidentEvidence, withdrawIncidentEvidence, type IncidentEvidence,
} from "../api/incidentsApi";
import { assertEvidenceFile, MIME_TYPES, saveEvidenceBlob } from "../lib/incidentEvidence";

const secondary = "rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm font-semibold text-slate-700 hover:bg-slate-50 disabled:opacity-50";
const primary = "rounded-xl bg-blue-600 px-4 py-2 text-sm font-semibold text-white hover:bg-blue-700 disabled:opacity-50";
const danger = "rounded-xl border border-amber-300 bg-amber-50 px-3 py-2 text-sm font-semibold text-amber-900 disabled:opacity-50";
type Selection = { file: File; operation: string };
type View = { phase: "loading" } | { phase: "denied" } | { phase: "error" } | { phase: "allowed"; files: IncidentEvidence[] };
const sizeLabel = (bytes: number) => bytes >= 1048576 ? (bytes / 1048576).toFixed(1) + " Mio" : Math.max(1, Math.ceil(bytes / 1024)) + " Kio";

/** Mounted only after opening a current, assigned-state incident in the school-admin workspace.
 * No assignee name comparison: the evidence-list RPC is the sole authorization gate.
 */
export function IncidentEvidencePanel({ incidentId, onScopeLost }: { incidentId: string; onScopeLost: () => void }) {
  const [view, setView] = useState<View>({ phase: "loading" });
  const [selection, setSelection] = useState<Selection | null>(null);
  const [confirm, setConfirm] = useState<IncidentEvidence | null>(null);
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState("");
  const [error, setError] = useState("");
  const epoch = useRef(0);
  const actionEpoch = useRef(0);
  const busyRef = useRef(false);
  const fileInput = useRef<HTMLInputElement>(null);
  const clearSelection = useCallback(() => {
    setSelection(null);
    if (fileInput.current) fileInput.current.value = "";
  }, []);
  const load = useCallback(async () => {
    const request = ++epoch.current;
    // No previously authorized rows remain on screen while checking access.
    setView({ phase: "loading" });
    setConfirm(null);
    try {
      const files = await listIncidentEvidence(incidentId);
      if (epoch.current === request) setView({ phase: "allowed", files });
    } catch (err) {
      if (epoch.current !== request) return request;
      clearSelection();
      setView({ phase: accessDenied(err) ? "denied" : "error" });
    }
    return request;
  }, [incidentId, clearSelection]);
  const invalidate = useCallback(() => { epoch.current++; actionEpoch.current++; }, []);
  useEffect(() => { void load(); return invalidate; }, [load, invalidate]);
  useEffect(() => {
    function refresh() {
      // Do not retain sensitive data when the tab becomes hidden.
      if (document.visibilityState === "hidden") {
        epoch.current++;
        actionEpoch.current++;
        busyRef.current = false;
        setBusy(false);
        setView({ phase: "loading" });
        clearSelection();
        setConfirm(null);
        setNotice("");
        setError("");
      } else { void load(); }
    }
    document.addEventListener("visibilitychange", refresh);
    return () => document.removeEventListener("visibilitychange", refresh);
  }, [load, clearSelection]);

  function choose(file: File | undefined) {
    setNotice(""); setError(""); setConfirm(null);
    if (!file) { clearSelection(); return; }
    try { assertEvidenceFile(file); setSelection({ file, operation: crypto.randomUUID() }); }
    catch (err) { clearSelection(); setError(err instanceof Error ? err.message : "Pièce invalide."); }
  }
  async function action(work: () => Promise<void>, success: string, kind: "upload" | "download" | "withdraw") {
    if (busyRef.current || view.phase !== "allowed") return;
    busyRef.current = true;
    const request = ++epoch.current;
    const operation = ++actionEpoch.current;
    setBusy(true); setError(""); setNotice("");
    try {
      await work();
      if (epoch.current !== request) return;
      if (kind === "upload") clearSelection();
      const checked = kind !== "download" ? await load() : request;
      if (epoch.current === checked && actionEpoch.current === operation) setNotice(success);
    } catch (err) {
      if (epoch.current !== request) return;
      if (accessDenied(err)) {
        clearSelection(); setConfirm(null); setView({ phase: "denied" });
        onScopeLost();
        return;
      }
      // Upload may have been committed even if its acknowledgement was lost.
      // Keep the same selection/operation ID for the retry. Never silently retry.
      setError(incidentError(err));
      if (kind !== "upload") await load();
    } finally {
      if (actionEpoch.current === operation) { busyRef.current = false; setBusy(false); }
    }
  }
  function upload(event: FormEvent) {
    event.preventDefault();
    if (!selection) return;
    const pending = selection;
    void action(async () => { await uploadIncidentEvidence(incidentId, pending.operation, pending.file); }, "Pièce enregistrée.", "upload");
  }
  function download(file: IncidentEvidence) {
    // Do not deliver a blob if the panel became hidden/unmounted while awaiting the server.
    const expected = epoch.current + 1;
    void action(async () => {
      const blob = await downloadIncidentEvidence(file);
      if (epoch.current === expected && document.visibilityState === "visible") saveEvidenceBlob(blob, file.label, file.mime);
    }, "Téléchargement demandé.", "download");
  }
  if (view.phase === "loading") return <p role="status" className="text-sm text-slate-600">Vérification des droits sur le dossier…</p>;
  if (view.phase === "denied") return <p className="rounded-lg bg-slate-50 p-3 text-sm text-slate-600">Pièces réservées au responsable ayant pris en charge ce dossier.</p>;
  if (view.phase === "error") return <div className="space-y-2"><p role="alert" className="text-sm text-red-700">Vérification des droits impossible. Les pièces restent masquées.</p><button type="button" className={secondary} onClick={() => void load()}>Réessayer la vérification</button></div>;
  const active = view.files.filter(f => f.state === "ready").length;
  return <section className="space-y-3 rounded-xl border border-slate-200 bg-slate-50 p-3 sm:p-4" aria-label="Pièces justificatives privées">
    <div className="flex flex-wrap items-start justify-between gap-2">
      <div>
        <h4 className="font-semibold text-slate-900">Pièces justificatives privées</h4>
        <p className="text-xs text-slate-600">Réservées au responsable assigné. {active}/5 pièces actives.</p>
      </div>
      <button type="button" className={secondary} disabled={busy} onClick={() => { setError(""); setNotice(""); void load(); }}>Actualiser les pièces</button>
    </div>
    {error && <p role="alert" className="text-sm text-red-700">{error}</p>}
    {notice && <p role="status" className="text-sm text-emerald-800">{notice}</p>}
    {!view.files.length ? <p className="text-sm text-slate-600">Aucune pièce jointe.</p> :
      <ul className="space-y-2">{view.files.map(file => <li key={file.id} className="rounded-lg border border-slate-200 bg-white p-3">
        <div className="flex flex-wrap items-start justify-between gap-2">
          <div className="min-w-0 break-all">
            <p className="text-sm font-semibold text-slate-900">{file.label}</p>
            <p className="text-xs text-slate-600">{sizeLabel(file.byte_size)} · {file.state === "withdrawn" ? "Retirée" : file.path ? "Disponible" : "Indisponible"}</p>
          </div>
          {file.state === "ready" && <div className="flex flex-wrap gap-2">
            <button type="button" className={secondary} disabled={busy || !file.path} onClick={() => download(file)} aria-label={"Télécharger " + file.label}>Télécharger</button>
            <button type="button" className={danger} disabled={busy} onClick={() => setConfirm(file)} aria-label={"Retirer " + file.label}>Retirer</button>
          </div>}
        </div>
      </li>)}</ul>}
    {confirm && <div className="space-y-2 rounded-xl border border-amber-200 bg-amber-50 p-3">
      <p className="text-sm text-amber-900"><strong>Retirer cette pièce ?</strong> Les nouveaux téléchargements seront bloqués. Le retrait est tracé ; le fichier n'est pas effacé.</p>
      <div className="flex flex-wrap gap-2">
        <button type="button" className={danger} disabled={busy} onClick={() => void action(async () => { await withdrawIncidentEvidence(incidentId, confirm.id); }, "Pièce retirée.", "withdraw")}>Confirmer le retrait</button>
        <button type="button" className={secondary} disabled={busy} onClick={() => setConfirm(null)}>Annuler le retrait</button>
      </div>
    </div>}
    <form onSubmit={upload} className="space-y-2 border-t border-slate-200 pt-3">
      <label className="block text-sm font-medium text-slate-700" htmlFor={"evidence-" + incidentId}>Ajouter une pièce</label>
      <input id={"evidence-" + incidentId} ref={fileInput} type="file" accept={MIME_TYPES.join(",")} disabled={busy || active >= 5}
        onChange={e => choose(e.target.files?.[0])} className="block w-full min-w-0 rounded-lg border border-slate-200 bg-white p-2 text-sm" />
      <p className="text-xs text-slate-600">PDF, JPEG ou PNG · 5 Mio maximum. Déposez uniquement les documents utiles au dossier.</p>
      {selection && <p className="break-all text-xs text-slate-700">{selection.file.name} · {sizeLabel(selection.file.size)}</p>}
      <button className={primary} disabled={busy || !selection || active >= 5}>{busy ? "Opération en cours…" : "Déposer la pièce"}</button>
    </form>
  </section>;
}
