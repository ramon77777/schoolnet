const guideDirectory = "/documents/guides";

const guides = [
  {
    id: "general",
    title: "Guide général d’utilisation",
    image: "guide-general.jpg",
    filename: "SCHOOLNET_V9_Guide_general_utilisation.pdf",
    pages: 25,
    size: "328 Ko",
    audience: "Apprenants, parents, enseignants et administrateurs",
    description: "Comprendre SCHOOLNET, créer et activer un compte, utiliser son espace et suivre les activités pédagogiques.",
    topics: ["Inscription et connexion", "Cours, évaluations et résultats", "Rôles, communication et suivi"],
  },
  {
    id: "etablissements",
    title: "Guide de gestion des établissements",
    image: "guide-etablissements.jpg",
    filename: "SCHOOLNET_V9_Guide_gestion_etablissements.pdf",
    pages: 28,
    size: "349 Ko",
    audience: "Directeurs et responsables d’établissement",
    description: "Intégrer une école à SCHOOLNET et organiser son fonctionnement pédagogique et administratif.",
    topics: ["Intégration et gestion des comptes", "Classes, matières et affectations", "Bulletins, vie scolaire et finances manuelles"],
  },
] as const;

export default function GuidesPage({ inDashboard = false }: { inDashboard?: boolean }) {
  return (
    <section className={inDashboard ? "mx-auto max-w-6xl space-y-6 pb-8" : "mx-auto max-w-7xl space-y-6 px-4 py-8 sm:px-6 lg:px-8 lg:py-12"} aria-labelledby="guides-title">
      <header className="overflow-hidden rounded-3xl bg-gradient-to-br from-[#102b52] via-blue-800 to-blue-600 px-6 py-8 text-white shadow-lg sm:px-9 sm:py-10">
        <h1 id="guides-title" className="text-3xl font-extrabold tracking-tight sm:text-4xl">Guides d’utilisation</h1>
        <p className="mt-3 max-w-2xl text-sm leading-7 text-blue-50 sm:text-base">
          Prenez en main SCHOOLNET, étape par étape. Consultez les deux manuels en ligne ou téléchargez-les gratuitement pour les garder à portée de main.
        </p>
      </header>
      <div className="grid gap-6 lg:grid-cols-2">
        {guides.map((guide) => {
          const pdf = guideDirectory + "/" + guide.filename;
          return (
            <article key={guide.id} aria-labelledby={"guide-" + guide.id} className="flex flex-col overflow-hidden rounded-3xl border border-slate-200 bg-white p-5 shadow-sm sm:p-6">
              <div className="flex items-start gap-4 sm:gap-6">
                <a href={pdf} target="_blank" rel="noopener noreferrer" aria-label={`Consulter le ${guide.title.toLowerCase()} (PDF, nouvel onglet)`} className="block w-28 shrink-0 rounded-lg bg-slate-100 ring-1 ring-slate-200 transition hover:shadow-lg focus-visible:outline focus-visible:outline-2 focus-visible:outline-blue-600 sm:w-36">
                  <img src={guideDirectory + "/" + guide.image} alt="" width="440" height="620" className="aspect-[440/620] w-full rounded-lg object-cover" />
                </a>
                <div className="min-w-0 flex-1">
                  <p className="text-xs font-semibold text-blue-700">SCHOOLNET V9 · 02 janvier 2027</p>
                  <h2 id={"guide-" + guide.id} className="mt-2 text-xl font-extrabold leading-snug text-slate-950">{guide.title}</h2>
                  <p className="mt-2 text-sm leading-6 text-slate-600">{guide.audience}</p>
                  <p className="mt-3 text-xs font-medium text-slate-500">PDF · {guide.pages} pages · {guide.size}</p>
                </div>
              </div>
              <p className="mt-5 text-sm leading-6 text-slate-700">{guide.description}</p>
              <ul className="mb-6 mt-3 space-y-2 text-sm leading-5 text-slate-600">
                {guide.topics.map((topic) => <li key={topic} className="flex items-start gap-2"><span aria-hidden="true" className="font-bold text-blue-600">✓</span>{topic}</li>)}
              </ul>
              <div className="mt-auto grid grid-cols-1 gap-3 sm:grid-cols-2">
                <a href={pdf} target="_blank" rel="noopener noreferrer" aria-label={`Lire en ligne : ${guide.title} (nouvel onglet)`} className="flex min-h-11 items-center justify-center rounded-xl border border-blue-200 px-4 py-3 text-center text-sm font-bold text-blue-700 transition hover:bg-blue-50 focus-visible:outline focus-visible:outline-2 focus-visible:outline-blue-600">Lire en ligne <span aria-hidden="true" className="ml-2">↗</span></a>
                <a href={pdf} download={guide.filename} aria-label={`Télécharger : ${guide.title} (PDF)`} className="flex min-h-11 items-center justify-center rounded-xl bg-blue-600 px-4 py-3 text-center text-sm font-bold text-white transition hover:bg-blue-700 focus-visible:outline focus-visible:outline-2 focus-visible:outline-blue-600">Télécharger PDF <span aria-hidden="true" className="ml-2">↓</span></a>
              </div>
            </article>
          );
        })}
      </div>
    </section>
  );
}
