export const informationPages = [
  { slug: "aide-inscription", label: "Aide à l’inscription" },
  { slug: "confidentialite", label: "Confidentialité" },
  { slug: "conditions-utilisation", label: "Règles d’utilisation" },
] as const;

export type InformationSlug = typeof informationPages[number]["slug"];

export const operatingPolicyPages = ["conditions-utilisation", "confidentialite"] as const;

/** Plain text sections: CMS text is rendered by React, never interpreted as HTML. */
export function splitInformationSections(body: string | null) {
  const sections: Array<{ title: string | null; text: string }> = [];
  let title: string | null = null;
  let lines: string[] = [];
  const flush = () => {
    const text = lines.join("\n").trim();
    if (title || text) sections.push({ title, text });
    lines = [];
  };
  for (const line of (body ?? "").split(/\r?\n/)) {
    if (line.startsWith("## ")) {
      flush();
      title = line.slice(3).trim();
    } else lines.push(line);
  }
  flush();
  return sections;
}
