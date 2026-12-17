import { useState } from "react";
import { Link } from "react-router-dom";
import { simulateRecovery, type Choice, type Review } from "../lib/schoolYearRecovery";

import YearRecoveryConfirmation from "./YearRecoveryConfirmation";
import type { RecoverySubmit } from "../lib/schoolYearRecoveryTransport";

type Props = { submit?: RecoverySubmit; review: Exclude<Review, { kind: "forward" }>; refresh: () => void };
const empty: Choice = { decision: "pending", classId: "" };

export default function YearRecoveryPanel({ review, refresh, submit }: Props) {
  const [choices, setChoices] = useState<Map<string, Choice>>(() => new Map());
  const [locked, setLocked] = useState(false);
  function change(id: string, value: Choice) {
    if (locked) return;
    setChoices(previous => new Map(previous).set(id, value));
  }
  const nav = (
    <nav className="flex flex-wrap gap-2" aria-label="Contrôles du registre">
      <Link to="/app/admin/enrollments" className="sn-btn-ghost">Inscriptions</Link>
      <Link to="/app/admin/classes" className="sn-btn-ghost">Classes</Link>
      <button type="button" className="sn-btn-ghost" onClick={refresh}>Actualiser le registre</button>
    </nav>
  );
  if (review.kind === "blocked") return (
    <main className="sn-card space-y-4 p-6">
      <h1 className="text-xl font-bold">Passage d’année suspendu</h1>
      <p role="alert">{review.reason}</p>
      {nav}
    </main>
  );
  const result = simulateRecovery(review, choices);
  return (
    <main className="space-y-5 pb-10">
      <header className="sn-card space-y-3 bg-gradient-to-r from-white to-blue-50 p-5 md:p-7">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <p className="text-xs font-bold uppercase tracking-widest text-blue-700">{submit ? "Administration · Recette locale" : "Administration · Simulation en lecture seule"}</p>
          {nav}
        </div>
        <h1 className="text-2xl font-extrabold text-slate-950">Inscriptions de {review.previous.name} à vérifier</h1>
        <p className="max-w-3xl text-sm text-slate-700">
          L’année {review.current.name} reste active. {submit ? "Les choix sont simulés avant confirmation." : "Les choix ci-dessous ne sont pas enregistrés."}
          Actualiser le registre ou quitter la page efface les choix locaux.
        </p>
      </header>
      <section aria-label="Bilan de la reprise" className="grid gap-3 sm:grid-cols-3">
        {[
          [review.sources.length, "Dossiers encore actifs en " + review.previous.name],
          [review.protectedCount, "Dossiers préservés en " + review.current.name],
          [result.pending, "Dossiers à compléter"],
        ].map(([value, name]) => (
          <div key={name} className="sn-card p-4">
            <div className="text-sm font-medium text-slate-600">{name}</div>
            <div className="mt-2 text-2xl font-bold tabular-nums text-blue-800">{value}</div>
          </div>
        ))}
      </section>
      {result.lines.map(({row, options, message, level, status}) => {
        const id = row.enrollment_id;
        const choice = choices.get(id) ?? empty;
        return (
          <article className="sn-card space-y-4 p-5 md:p-6" key={id}>
            <div>
              <h2 className="font-bold text-slate-900">{row.student_name || "Apprenant"}</h2>
              <p className="text-sm text-slate-600">{row.enrollment_number || "Sans numéro"} · {row.class_name} · {review.previous.name}</p>
            </div>
            <div className="grid gap-4 md:grid-cols-2">
              <label className="block space-y-1 text-sm font-semibold">
                <span>Décision à simuler</span>
                <select className="sn-input w-full" value={choice.decision} disabled={locked}
                  onChange={e => change(id, {decision: e.target.value as Choice["decision"], classId: ""})}>
                  <option value="pending">En attente</option>
                  <option value="re_enroll">Réinscription en classe supérieure</option>
                  <option value="repeat">Redoublement</option>
                  <option value="leave">Départ ou non-réinscription</option>
                </select>
              </label>
              {level && <label className="block space-y-1 text-sm font-semibold">
                <span>Classe d’accueil · {level} · {review.current.name}</span>
                <select className="sn-input w-full" value={choice.classId} disabled={locked || !options.length}
                  onChange={e => change(id, {...choice, classId: e.target.value})}>
                  <option value="">{options.length ? "Choisir la classe" : "Aucune classe compatible"}</option>
                  {options.map(c => <option key={c.id} value={c.id}>{c.name}</option>)}
                </select>
              </label>}
            </div>
            <p role="status" className={status === "projected"
              ? "rounded-xl bg-blue-50 p-3 text-sm text-blue-950"
              : "rounded-xl bg-amber-50 p-3 text-sm text-amber-950"}>{message}</p>
            {submit && result.complete && status === "projected" && review.sources.length === 1 &&
              <YearRecoveryConfirmation key={id + "|" + choice.decision + "|" + choice.classId}
                review={review} row={row} choice={choice} submit={submit}
                lockChoices={() => setLocked(true)} />}
          </article>
        );
      })}
      <footer className="sn-card flex flex-wrap items-center justify-between gap-4 p-5">
        <p role="status" className="max-w-3xl text-sm text-slate-700">
          {result.projection
            ? "Simulation complète. Nouvelles inscriptions prévues · " + result.projection.newRegistrations +
              ". Départs · " + result.projection.departures + ". Les choix seuls ne modifient aucun dossier."
            : "Simulation incomplète. La clôture et la création d’inscriptions restent bloquées."}
        </p>
        <button className="sn-btn-ghost" type="button" disabled={locked || !choices.size}
          onClick={() => setChoices(new Map())}>Effacer les choix simulés</button>
      </footer>
    </main>
  );
}
