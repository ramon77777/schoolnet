// SCHOOLNET launch starter resources. Existing catalog entries are the authority:
// a CMS file or external URL always wins; visibility remains controlled by the CMS.
const launchResources: Readonly<Record<string, string>> = Object.freeze({
  "e2975cb8-3b6d-425f-9c90-63f07bd37ba8": "fiches-francais-cm2",
  "9b4ab0c4-6ec6-4317-b819-14ed056eab68": "francais-comprehension-6e",
  "0d438ba9-991a-4920-b85b-e3b0b348a57a": "mathematiques-exercices-6e",
  "8d7ddc7c-c200-4d1c-81cf-cda0f3ca69c2": "methode-travail-scolaire",
  "879a0119-c1a9-45bd-941b-6305ba296846": "revisions-mathematiques-cm2",
  "c701cb55-7654-480b-90bc-8cc363b40d8d": "sciences-decouverte-vivant-5e",
});
type CatalogItem = {id:string; slug:string; file_url:string|null; external_url:string|null; is_visible?:boolean};

export function bundledLibraryResource(item: Pick<CatalogItem,"id"|"slug">): string {
  // Prevent accidental substitution if an existing catalog entry is repurposed.
  const slug = launchResources[item.id];
  return slug && slug === item.slug ? `/documents/bibliotheque/${slug}.pdf` : "";
}

export function resolveLibraryResource(item: CatalogItem): string {
  if (item.is_visible === false) return "";
  return item.file_url?.trim() || item.external_url?.trim() || bundledLibraryResource(item);
}
