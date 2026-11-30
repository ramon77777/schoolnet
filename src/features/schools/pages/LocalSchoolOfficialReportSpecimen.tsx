import { useState } from "react";
import { Link } from "react-router-dom";
import { isS4D3LLocalLab } from "@/features/official-documents/lib/schoolBulletinLocalLabGuard";
import {
  SPECIMEN_IDENTITY,
  displaySpecimenNumber,
  specimenSubjectPoints,
  specimenSubjects,
  specimenTotals,
  type SpecimenVariant,
} from "@/features/schools/lib/schoolOfficialReportSpecimen";

function SignatureSpace({ label }: { label: string }) {
  return <div className="min-h-24 rounded-xl border border-slate-200 bg-slate-50/80 p-4">
    <p className="text-xs font-bold uppercase tracking-widest text-slate-500">{label}</p>
    <div className="mt-10 border-t border-dashed border-slate-300 pt-2 text-[11px] text-slate-400">
      Visa / signature non renseigné
    </div>
  </div>;
}

export default function LocalSchoolOfficialReportSpecimen() {
  const localApprovalLab = typeof window !== "undefined" && isS4D3LLocalLab({
    dev: import.meta.env.DEV,
    explicitLabOptIn: import.meta.env.VITE_SCHOOLNET_S4D3L_LAB,
    locationHostname: window.location.hostname,
    supabaseUrl: String(import.meta.env.VITE_SUPABASE_URL ?? ""),
  });
  const [variant, setVariant] = useState<SpecimenVariant>("complete");
  const subjects = specimenSubjects(variant);
  const totals = specimenTotals(subjects);
  const complete = totals.averageOn20 !== null;

  return <main className="space-y-5 pb-12" data-testid="s4d3-report-specimen">
    <header className="sn-card bg-gradient-to-r from-white via-blue-50 to-indigo-100 p-6 md:p-8">
      <p className="text-xs font-extrabold uppercase tracking-widest text-indigo-700">
        SCHOOLNET V2 · S4-D.3 · CONCEPTION DES BULLETINS
      </p>
      <h1 className="mt-2 text-2xl font-extrabold tracking-tight text-slate-950 md:text-3xl">
        Maquette du bulletin officiel V2
      </h1>
      <p className="mt-2 max-w-3xl text-sm leading-6 text-slate-700">
        Proposition visuelle à valider pour les bulletins scolaires. Toutes les informations
        ci-dessous sont fictives et ne proviennent d'aucun élève ni établissement réel.
      </p>
      <div className="mt-4 flex flex-wrap gap-2">
        {localApprovalLab && <Link
          to="/app/school/approval-lab?schoolnet_s4d3l_lab=1"
          className="sn-btn-ghost inline-flex">
          Laboratoire de validation local · Comptes fictifs
        </Link>}
        <Link to="/app/school/report-readiness" className="sn-btn-ghost inline-flex">
          ← Préparation des bulletins
        </Link>
        <Link to="/app/school/dashboard" className="sn-btn-ghost inline-flex">
          Mon établissement
        </Link>
      </div>
    </header>

    <section className="sn-card p-5 md:p-6" aria-label="Variantes du document fictif">
      <div className="flex flex-col gap-4 md:flex-row md:items-center md:justify-between">
        <div>
          <h2 className="text-base font-bold text-slate-950">Scénarios de conception</h2>
          <p className="mt-1 max-w-xl text-xs leading-5 text-slate-600">
            Comparez l'apparence d'un bulletin fictif complet et celle d'un dossier
            comportant une matière sans moyenne. Aucun enregistrement n'est effectué.
          </p>
        </div>
        <div className="flex flex-wrap gap-2" role="group" aria-label="Choisir le scénario fictif">
          <button type="button" aria-pressed={variant === "complete"}
            onClick={() => setVariant("complete")}
            className={"rounded-xl px-4 py-2 text-sm font-semibold transition-colors " +
              (variant === "complete"
                ? "bg-blue-600 text-white shadow-sm"
                : "border border-slate-200 bg-white text-slate-700 hover:bg-slate-50")}>
            Exemple complet
          </button>
          <button type="button" aria-pressed={variant === "incomplete"}
            onClick={() => setVariant("incomplete")}
            className={"rounded-xl px-4 py-2 text-sm font-semibold transition-colors " +
              (variant === "incomplete"
                ? "bg-blue-600 text-white shadow-sm"
                : "border border-slate-200 bg-white text-slate-700 hover:bg-slate-50")}>
            Matière manquante
          </button>
        </div>
      </div>
      <div role="status" className="mt-4 rounded-xl border border-amber-200 bg-amber-50 px-4 py-3 text-xs font-medium leading-5 text-amber-950">
        SPÉCIMEN — DOCUMENT NON OFFICIEL. Matières, coefficients, notes,
        appréciations, identité et effectif sont exclusivement illustratifs.
        Cette page ne génère, ne signe et ne publie aucun bulletin.
      </div>
    </section>

    <article aria-label="Spécimen fictif du bulletin trimestriel"
      className="relative mx-auto w-full max-w-[1060px] overflow-hidden rounded-2xl border border-slate-200 bg-white shadow-[0_22px_65px_-35px_rgba(15,23,42,0.42)]">
      <div className="h-2 bg-gradient-to-r from-blue-700 via-indigo-600 to-sky-400" />
      <div className="pointer-events-none absolute inset-x-0 top-1/3 z-0 overflow-hidden text-center"
        aria-hidden="true">
        <p className="-rotate-12 select-none whitespace-nowrap text-5xl font-black tracking-[0.12em] text-slate-900 opacity-[0.045] sm:text-7xl">
          SPÉCIMEN · FICTIF
        </p>
      </div>
      <div className="relative z-10 p-5 md:p-9 lg:p-11">
        <div className="flex flex-col gap-5 border-b border-slate-200 pb-6 sm:flex-row sm:items-center sm:justify-between">
          <div className="flex items-center gap-4">
            <div className="flex h-16 w-16 shrink-0 items-center justify-center rounded-2xl border border-blue-100 bg-blue-50 text-xl font-black tracking-tight text-blue-700">
              SN
            </div>
            <div>
              <p className="text-xs font-extrabold uppercase tracking-[0.16em] text-blue-700">
                Établissement fictif
              </p>
              <p className="mt-1 text-base font-extrabold leading-6 text-slate-950 sm:text-lg">
                {SPECIMEN_IDENTITY.school}
              </p>
              <p className="text-xs text-slate-500">
                {SPECIMEN_IDENTITY.schoolLocation} · {SPECIMEN_IDENTITY.schoolCode}
              </p>
            </div>
          </div>
          <div className="self-start rounded-xl border border-blue-100 bg-blue-50 px-4 py-3 text-left sm:text-right">
            <p className="text-[10px] font-bold uppercase tracking-widest text-blue-700">Année scolaire simulée</p>
            <p className="mt-1 text-lg font-extrabold text-blue-950">{SPECIMEN_IDENTITY.schoolYear}</p>
            <p className="text-xs font-semibold text-slate-600">{SPECIMEN_IDENTITY.period}</p>
          </div>
        </div>

        <div className="py-6 text-center">
          <p className="text-[11px] font-bold uppercase tracking-[0.2em] text-blue-700">
            Modèle de présentation · V2
          </p>
          <h2 className="mt-1 text-xl font-black uppercase tracking-wide text-slate-950 sm:text-2xl">
            Bulletin trimestriel
          </h2>
          <p className="mt-2 text-xs font-semibold text-red-700">
            ÉCHANTILLON SANS VALEUR ADMINISTRATIVE
          </p>
        </div>

        <section className="grid gap-3 rounded-2xl border border-slate-200 bg-slate-50/70 p-4 sm:grid-cols-2 lg:grid-cols-4"
          aria-label="Identité fictive du bulletin">
          {[
            { label: "Élève (fictif)", value: SPECIMEN_IDENTITY.learner },
            { label: "Matricule fictif", value: SPECIMEN_IDENTITY.registration },
            { label: "Classe", value: SPECIMEN_IDENTITY.className },
            { label: "Effectif fictif", value: SPECIMEN_IDENTITY.classSize },
          ].map(item => <div key={item.label} className="min-w-0">
            <p className="text-[10px] font-bold uppercase tracking-wide text-slate-500">{item.label}</p>
            <p className="mt-1 break-words text-sm font-bold text-slate-900">{item.value}</p>
          </div>)}
        </section>

        <section className="mt-7" aria-labelledby="specimen-marks-title">
          <div className="mb-3 flex flex-wrap items-baseline justify-between gap-2">
            <h3 id="specimen-marks-title" className="text-base font-extrabold text-slate-950">
              Résultats par matière
            </h3>
            <span className="text-[11px] text-slate-500">Notes fictives sur 20 · liste indicative</span>
          </div>

          <div className="hidden overflow-x-auto rounded-xl border border-slate-200 md:block">
            <table className="min-w-[740px] w-full border-collapse text-left text-xs">
              <thead className="bg-blue-950 text-white">
                <tr>
                  <th scope="col" className="px-4 py-3 font-bold">Matière (exemple)</th>
                  <th scope="col" className="px-3 py-3 text-center font-bold">Coef.</th>
                  <th scope="col" className="px-3 py-3 text-center font-bold">Moy. /20</th>
                  <th scope="col" className="px-3 py-3 text-center font-bold">Points</th>
                  <th scope="col" className="px-4 py-3 font-bold">Appréciation illustrative</th>
                </tr>
              </thead>
              <tbody>
                {subjects.map((row, index) => <tr key={row.id}
                  className={index % 2 ? "bg-slate-50/90" : "bg-white"}>
                  <th scope="row" className="border-t border-slate-100 px-4 py-3 font-semibold text-slate-950">
                    {row.name}
                  </th>
                  <td className="border-t border-slate-100 px-3 py-3 text-center tabular-nums">
                    {row.coefficient}
                  </td>
                  <td className={"border-t border-slate-100 px-3 py-3 text-center font-bold tabular-nums " +
                    (row.averageOn20 === null ? "text-amber-700" : "text-slate-900")}>
                    {displaySpecimenNumber(row.averageOn20)}
                  </td>
                  <td className="border-t border-slate-100 px-3 py-3 text-center tabular-nums">
                    {displaySpecimenNumber(specimenSubjectPoints(row))}
                  </td>
                  <td className="border-t border-slate-100 px-4 py-3 leading-5 text-slate-600">
                    {row.appreciation}
                  </td>
                </tr>)}
              </tbody>
              <tfoot className="border-t-2 border-blue-200 bg-blue-50 font-extrabold text-blue-950">
                <tr>
                  <th scope="row" className="px-4 py-3">Total / bilan fictif</th>
                  <td className="px-3 py-3 text-center">{totals.totalCoefficient}</td>
                  <td className="px-3 py-3 text-center">
                    {displaySpecimenNumber(totals.averageOn20)}
                  </td>
                  <td className="px-3 py-3 text-center">
                    {displaySpecimenNumber(totals.weightedPoints)}
                  </td>
                  <td className="px-4 py-3">
                    {complete ? "Exemple complet, non validé" : "Exemple incomplet"}
                  </td>
                </tr>
              </tfoot>
            </table>
          </div>

          <div className="space-y-2 md:hidden">
            {subjects.map(row => <div key={row.id}
              className="rounded-xl border border-slate-200 bg-slate-50/70 p-3">
              <p className="text-sm font-bold text-slate-950">{row.name}</p>
              <div className="mt-2 grid grid-cols-3 gap-2 text-xs">
                <div><p className="text-slate-500">Coef.</p><p className="font-bold">{row.coefficient}</p></div>
                <div><p className="text-slate-500">Moyenne</p><p className="font-bold">
                  {displaySpecimenNumber(row.averageOn20)}
                </p></div>
                <div><p className="text-slate-500">Points</p><p className="font-bold">
                  {displaySpecimenNumber(specimenSubjectPoints(row))}
                </p></div>
              </div>
              <p className="mt-2 text-xs leading-5 text-slate-600">{row.appreciation}</p>
            </div>)}
          </div>
        </section>

        <section className="mt-6 grid gap-4 lg:grid-cols-[1fr_1.1fr]" aria-label="Bilan fictif">
          <div className="rounded-2xl border border-blue-200 bg-blue-50 p-5">
            <p className="text-[11px] font-extrabold uppercase tracking-widest text-blue-700">
              Moyenne générale de démonstration
            </p>
            <p className="mt-2 text-3xl font-black tabular-nums text-blue-950">
              {complete ? displaySpecimenNumber(totals.averageOn20) + " /20" : "Non calculable"}
            </p>
            <p className="mt-2 text-xs leading-5 text-blue-900">
              {complete
                ? "Valeur fictive pondérée uniquement pour illustrer l'emplacement et le format."
                : String(totals.missingSubjects) +
                  " matière(s) sans moyenne : aucune moyenne générale, aucun zéro suppléé."}
            </p>
            <div className="mt-4 border-t border-blue-200 pt-3 text-xs text-blue-950">
              <strong>Rang :</strong> Non défini — règles de classement à valider.
            </div>
          </div>
          <div className="rounded-2xl border border-slate-200 p-5">
            <p className="text-[11px] font-extrabold uppercase tracking-widest text-slate-600">
              Appréciation générale — illustration
            </p>
            <p className="mt-3 text-sm leading-6 text-slate-700">
              {complete
                ? "Exemple de formulation : résultats satisfaisants, poursuivre les efforts avec régularité."
                : "À compléter après réception et validation de toutes les évaluations requises."}
            </p>
            <div className="mt-4 border-t border-slate-200 pt-3 text-sm text-slate-700">
              <span className="font-bold">Décision du conseil :</span>{" "}
              À déterminer — aucune décision simulée n'est applicable.
            </div>
          </div>
        </section>

        <section className="mt-7" aria-labelledby="specimen-signatures">
          <h3 id="specimen-signatures" className="mb-3 text-base font-extrabold text-slate-950">
            Visas et signatures — emplacements proposés
          </h3>
          <div className="grid gap-3 sm:grid-cols-3">
            <SignatureSpace label="Professeur principal" />
            <SignatureSpace label="Direction de l'établissement" />
            <SignatureSpace label="Parent / tuteur" />
          </div>
        </section>

        <footer className="mt-7 flex flex-col gap-2 border-t border-slate-200 pt-4 text-[11px] leading-5 text-slate-500 sm:flex-row sm:items-center sm:justify-between">
          <span>SCHOOLNET · Structure illustrative · Non signé · Non archivé</span>
          <strong className="uppercase tracking-wide text-rose-700">
            SPÉCIMEN — NE PAS UTILISER COMME BULLETIN
          </strong>
        </footer>
      </div>
    </article>

    <section className="sn-card p-5 md:p-6">
      <h2 className="font-bold text-slate-950">Éléments à valider avant une version officielle</h2>
      <p className="mt-2 text-sm leading-6 text-slate-700">
        Champs administratifs obligatoires, référentiel exact des matières,
        coefficients applicables, règles de classement, mentions, visas,
        mécanisme de gel et conditions de publication doivent encore être approuvés.
        La présente maquette ne remplace pas les bulletins V1.
      </p>
    </section>
  </main>;
}
