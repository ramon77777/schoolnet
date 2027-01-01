import { useCallback, useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { supabase } from "@/lib/supabaseClient";
import { isExampleContact } from "@/features/public/lib/contactDetails";
import { informationPages } from "@/features/public/lib/informationPages";

type Snapshot = { pages: number; officialContacts: boolean; offers: number; draftOffers: number };
type Props = { onEdit: (tab: "pages" | "contact" | "policies") => void };

export default function AdminPublicOpeningPanel({ onEdit }: Props) {
  const [snapshot, setSnapshot] = useState<Snapshot | null>(null);
  const [error, setError] = useState(false);
  const [loading, setLoading] = useState(true);
  const reload = useCallback(async () => {
    setLoading(true);
    setSnapshot(null);
    setError(false);
    try {
      const [pages, contacts, offers] = await Promise.all([
        supabase.from("public_pages").select("slug,title,body,is_visible").in("slug", informationPages.map(page => page.slug)),
        supabase.from("public_contact_items").select("item_type,value,href,is_visible").in("item_type", ["email", "phone"]),
        supabase.from("public_pricing_plans").select("is_visible"),
      ]);
      if (pages.error || contacts.error || offers.error) throw new Error("Chargement incomplet");
      setSnapshot({
        pages: (pages.data ?? []).filter(page => page.is_visible && page.title?.trim() && page.body?.trim()).length,
        officialContacts: ["email", "phone"].every(type => (contacts.data ?? []).some(item =>
          item.item_type === type && item.is_visible && item.value?.trim() &&
          item.value.trim().toLowerCase() !== "à renseigner" && !isExampleContact(item))),
        offers: (offers.data ?? []).filter(offer => offer.is_visible).length,
        draftOffers: (offers.data ?? []).filter(offer => !offer.is_visible).length,
      });
    } catch {
      setError(true);
    } finally {
      setLoading(false);
    }
  }, []);
  useEffect(() => { void reload(); }, [reload]);

  return <section className="sn-card p-5 sm:p-7">
    <div className="flex flex-wrap items-start justify-between gap-4">
      <div><h2 className="text-xl font-bold text-slate-950">Préparation de l’ouverture générale</h2>
        <p className="mt-2 max-w-3xl text-sm leading-6 text-slate-600">Les contenus publiés et les coordonnées sont vérifiés ici. La décision d’ouverture nécessite aussi les validations ci-dessous ; une page visible ne vaut pas validation de son contenu.</p></div>
      <button type="button" className="sn-btn-ghost" disabled={loading} onClick={() => void reload()}>{loading ? "Vérification…" : "Actualiser les contrôles"}</button>
    </div>
    {error && <p role="alert" className="mt-5 rounded-xl bg-red-50 p-4 text-red-800">Contrôle indisponible. Aucun état de préparation ne peut être confirmé. Réessayez avec « Actualiser les contrôles ».</p>}
    {snapshot && <div className="mt-6 grid gap-4 md:grid-cols-2">
      <div className="rounded-2xl border border-slate-200 p-5"><h3 className="font-semibold">Pages d’information</h3>
        <p className="mt-2 text-sm text-slate-600">{snapshot.pages} / {informationPages.length} pages renseignées et visibles : aide, confidentialité et règles d’utilisation.</p>
        <button type="button" className="mt-3 font-semibold text-blue-700" onClick={() => onEdit("pages")}>Relire et modifier les pages →</button></div>
      <div className="rounded-2xl border border-slate-200 p-5"><h3 className="font-semibold">Coordonnées de l’assistance</h3>
        <p className="mt-2 text-sm text-slate-600">{snapshot.officialContacts ? "E-mail et téléphone renseignés. Vérifier leur fonctionnement avant lancement." : "À compléter : les coordonnées absentes ou d’exemple ne constituent pas une assistance opérationnelle."}</p>
        <button type="button" className="mt-3 font-semibold text-blue-700" onClick={() => onEdit("contact")}>Modifier les coordonnées →</button></div>
      <div className="rounded-2xl border border-amber-200 bg-amber-50 p-5"><h3 className="font-semibold">Informations et confidentialité — validation à consigner</h3>
        <p className="mt-2 text-sm leading-6 text-slate-700">Relire les durées proposées, compléter l’adresse et les contacts, puis vérifier les informations sur les prestataires, les transferts et les formalités applicables avant l’ouverture.</p>
        <button type="button" className="mt-3 font-semibold text-blue-700" onClick={() => onEdit("policies")}>Adapter les modalités et la conservation →</button></div>
      <div className="rounded-2xl border border-amber-200 bg-amber-50 p-5"><h3 className="font-semibold">Offres et paiements — décision à consigner</h3>
        <p className="mt-2 text-sm leading-6 text-slate-700">{snapshot.offers} offre(s) visible(s) et {snapshot.draftOffers} brouillon(s) à relire. Confirmer le contenu, les tarifs, le calendrier, les moyens de paiement et les conditions d’annulation avant toute souscription payante. Le suivi d’abonnement reste administratif.</p>
        <Link className="mt-3 inline-block font-semibold text-blue-700" to="/app/admin/subscriptions">Gérer les offres et abonnements →</Link></div>
      <div className="rounded-2xl border border-amber-200 bg-amber-50 p-5"><h3 className="font-semibold">Sauvegarde et restauration — preuve à consigner</h3>
        <p className="mt-2 text-sm leading-6 text-slate-700">Vérifier une sauvegarde récente de la base et des documents, puis une restauration dans une cible isolée. La publication du code ne valide pas la récupération des données.</p></div>
      <div className="rounded-2xl border border-amber-200 bg-amber-50 p-5"><h3 className="font-semibold">Première classe pilote — recette réelle à organiser</h3>
        <p className="mt-2 text-sm leading-6 text-slate-700">Avec de nouvelles admissions autorisées, vérifier les accès apprenant, parent et enseignant, les activités et une séance vidéo. Conserver les inscriptions existantes et noter les résultats avant généralisation.</p>
        <Link className="mt-3 inline-block font-semibold text-blue-700" to="/app/admin/classes">Consulter les classes →</Link></div>
    </div>}
  </section>;
}
