import { Link } from "react-router-dom";
import PublicPageContent from "@/features/public/components/PublicPageContent";
import { splitInformationSections, type InformationSlug } from "@/features/public/lib/informationPages";

export default function PublicInformationPage({ slug }: { slug: InformationSlug }) {
  return <PublicPageContent slug={slug}>{page => (
    <article className="mx-auto max-w-4xl px-4 py-12 sm:px-6 lg:py-16">
      <header className="rounded-3xl bg-gradient-to-br from-blue-600 to-indigo-700 p-7 text-white shadow-lg sm:p-10">
        {page.eyebrow && <p className="text-xs font-bold uppercase tracking-widest text-blue-100">{page.eyebrow}</p>}
        <h1 className="mt-3 text-3xl font-black tracking-tight sm:text-4xl">{page.title || page.nav_title}</h1>
        {page.intro && <p className="mt-5 whitespace-pre-line leading-7 text-blue-50">{page.intro}</p>}
      </header>
      <div className="mt-8 space-y-5">
        {splitInformationSections(page.body).map((section, index) => (
          <section key={index} className="rounded-2xl border border-slate-200 bg-white p-6 shadow-sm sm:p-8">
            {section.title && <h2 className="text-xl font-bold text-slate-950">{section.title}</h2>}
            {section.text && <p className="mt-3 whitespace-pre-line leading-8 text-slate-600">{section.text}</p>}
          </section>
        ))}
      </div>
      <nav aria-label="Informations utiles" className="mt-8 flex flex-wrap gap-4 text-sm font-semibold text-blue-700">
        <Link to="/aide-inscription">Aide à l’inscription</Link>
        <Link to="/confidentialite">Confidentialité</Link>
        <Link to="/conditions-utilisation">Règles d’utilisation</Link>
        <Link to="/contact">Contact</Link>
      </nav>
    </article>
  )}</PublicPageContent>;
}
