// SCHOOLNET — Tableau de bord local intentionnellement limite.
 // Aucun acces aux modules scolaires historiques tant que leur RLS
 // n'est pas isolee par etablissement et recette.
import { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { useAuth } from "@/lib/auth/AuthProvider";
import { getAdminSchools, type SchoolRecord } from "@/features/schools/lib/schoolManagementApi";

export default function LocalSchoolDashboard() {
  const { user, loading: authLoading } = useAuth();
  const [schools, setSchools] = useState<SchoolRecord[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (authLoading || !user?.id || user.isDemo) return;
    let cancelled = false;
    void getAdminSchools()
      .then((data) => { if (!cancelled) setSchools(data); })
      .catch(() => {
        if (!cancelled) {
          setError("Impossible de charger vos établissements autorisés.");
          setSchools([]);
        }
      })
      .finally(() => { if (!cancelled) setLoading(false); });
    return () => { cancelled = true; };
  }, [user?.id, user?.isDemo, authLoading]);

  const isLoading = authLoading || (Boolean(user?.id) && !user?.isDemo && loading);
  const visibleSchools = user?.id && !user.isDemo ? schools : [];

  return (
    <main className="space-y-6 pb-10">
      <header className="sn-card bg-gradient-to-r from-white via-blue-50 to-indigo-50 p-6 md:p-8">
        <p className="text-xs font-bold uppercase tracking-[0.15em] text-indigo-700">
          SCHOOLNET · Administration d'établissement
        </p>
        <h1 className="mt-2 text-2xl font-extrabold tracking-tight text-slate-950 md:text-3xl">
          Bienvenue dans votre espace
        </h1>
        <p className="mt-2 max-w-3xl text-sm leading-6 text-slate-600">
          Cet espace est indépendant de l'administration centrale SCHOOLNET.
          Vous ne pouvez consulter que les établissements auxquels votre compte est rattaché.
        </p>
      </header>

      <section className="sn-card space-y-3 p-5 md:p-6">
        <h2 className="text-lg font-bold text-slate-950">Mon établissement</h2>
        {isLoading ? <p className="text-sm text-slate-600">Vérification des droits…</p> : null}
        {error && <p role="alert" className="rounded-xl bg-red-50 p-3 text-sm text-red-800">{error}</p>}
        {!isLoading && visibleSchools.length === 0 && (
          <p className="rounded-xl bg-amber-50 p-4 text-sm text-amber-900">
            Aucun établissement actif n'est associé à ce compte.
            Contactez le Super Administrateur SCHOOLNET.
          </p>
        )}
        {visibleSchools.map((school) => (
          <article key={school.id} className="rounded-xl border border-slate-200 p-4">
            <p className="text-base font-bold text-slate-900">{school.name}</p>
            <p className="mt-1 font-mono text-xs text-slate-500">{school.code}</p>
            <p className="mt-2 text-xs font-semibold text-emerald-700">
              Accès local vérifié
            </p>
          </article>
        ))}
      </section>

      <section className="sn-card space-y-3 p-5 md:p-6">
        <h2 className="text-lg font-bold text-slate-950">Modules scolaires</h2>
        <p className="text-sm leading-6 text-slate-600">
          Les classes (S2-A/S2-B), les enseignants (S3-A) et les élèves
          (S3-B) sont activés côté serveur, avec contrôle des droits locaux.
          Les affectations pédagogiques (S3-C) sont désormais installées
          côté serveur, avec contrôle des droits de l'établissement. Les modifications sont réservées
          au site officiel SCHOOLNET. Les bulletins et les autres modules
          seront ouverts ensuite, un par un.
          Aucun accès global n'est attribué à ce compte.
        </p>
        <div className="flex flex-wrap gap-3">
          <Link to="/app/school/classes" className="sn-btn-ghost inline-flex">
            Consulter mes classes
          </Link>
          <Link to="/app/school/teachers" className="sn-btn-ghost inline-flex">
            Consulter mes enseignants
          </Link>
          <Link to="/app/school/students" className="sn-btn-ghost inline-flex">
            Consulter mes élèves
          </Link>
          <Link to="/app/school/assignments" className="sn-btn-ghost inline-flex">
            Consulter les affectations
          </Link>
          <Link to="/app/school/attendance" className="sn-btn-ghost inline-flex">
            Présences officielles
          </Link>
          <Link to="/app/school/report-readiness" className="sn-btn-ghost inline-flex">
            Préparation des bulletins · S4-D.2
          </Link>
          <Link to="/app/school/report-specimen" className="sn-btn-ghost inline-flex">
            Maquette de bulletin · S4-D.3
          </Link>
          <Link to="/app/school/pedagogy" className="sn-btn-primary inline-flex">
            Pilotage pédagogique · S4-A
          </Link>
          <Link to="/app/school/courses" className="sn-btn-ghost inline-flex">
            Cours officiels · S4-B.1
          </Link>
          <Link to="/app/school/official-general-averages" className="sn-btn-ghost inline-flex">
            Moyennes générales · S4-C.4
          </Link>
          <Link to="/app/profile" className="sn-btn-ghost inline-flex">
            Consulter mon profil
          </Link>
        </div>
      </section>
    </main>
  );
}
