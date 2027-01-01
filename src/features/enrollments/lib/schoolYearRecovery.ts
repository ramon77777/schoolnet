// Lot 5.D — étude en mémoire d'une année déjà ouverte. Aucun ordre d'écriture.
export type Year = {
  id: string; name: string; starts_on: string; ends_on: string; is_current: boolean;
};
export type Level = { id: number; name: string; order_index: number };
export type Group = {
  id: string; name: string; level_id: number; school_id: string | null;
  school_year: string; school_year_id: string | null; learning_context: string; max_students?: number | null;
};
export type Registration = {
  enrollment_id: string; student_id: string; school_year_id: string; class_id: string;
  status: string; student_name: string | null; enrollment_number: string | null; class_name: string;
};
export type Register = {
  years: Year[]; classes: Group[]; levels: Level[]; enrollments: Registration[];
};
export type Choice = { decision: "pending" | "re_enroll" | "repeat" | "leave"; classId: string };
export type Recovery = {
  kind: "recovery"; previous: Year; current: Year; sources: Registration[];
  protectedCount: number; levels: Level[]; classes: Group[];
};
export type Review = Recovery | { kind: "forward" } | { kind: "blocked"; reason: string };

const validId = (v: unknown): v is string => typeof v === "string" && !!v.trim();
const validDate = (v: string) => {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(v)) return false;
  const d = new Date(v + "T00:00:00Z");
  return Number.isFinite(+d) && d.toISOString().slice(0, 10) === v;
};
const unique = (ids: (string | number)[]) => new Set(ids).size === ids.length;
const block = (reason: string): Review => ({ kind: "blocked", reason });
function inScope(c: Group, year: Year) {
  return c.school_id === null && c.learning_context === "legacy_unclassified" &&
    (c.school_year_id === year.id || (c.school_year_id === null && c.school_year === year.name));
}

// Les données visibles ne remplacent jamais les vérifications transactionnelles du serveur.
export function reviewYears(data: Register, today: string): Review {
  const { years, classes, levels, enrollments } = data;
  const current = years.filter(y => y.is_current === true);
  if (current.length !== 1 || !validDate(today) ||
      years.some(y => !validId(y.id) || !validId(y.name) || typeof y.is_current !== "boolean" ||
        !validDate(y.starts_on) || !validDate(y.ends_on) || y.starts_on >= y.ends_on) ||
      !unique(years.map(y => y.id)) || !unique(years.map(y => y.name))) {
    return block("Vérifier le calendrier et l’unicité de l’année active.");
  }
  const [target] = current;
  const ordered = [...years].sort((a, b) => a.starts_on.localeCompare(b.starts_on));
  if (ordered.some((y, i) => i > 0 && ordered[i - 1].ends_on >= y.starts_on))
    return block("Deux années scolaires se chevauchent. Contrôler les dates.");
  const known = new Set(years.map(y => y.id));
  if (!unique(enrollments.map(e => e.enrollment_id)) ||
      enrollments.some(e => !validId(e.student_id) || !validId(e.enrollment_id) ||
        !validId(e.class_id) || !known.has(e.school_year_id) ||
        !["draft", "active", "completed", "cancelled", "withdrawn"].includes(e.status))) {
    return block("Le registre contient une référence manquante ou un statut incohérent.");
  }
  const active = enrollments.filter(e => e.status === "active");
  const sources = active.filter(e => e.school_year_id !== target.id);
  if (!sources.length) return { kind: "forward" };
  const previous = ordered[ordered.indexOf(target) - 1];
  if (!previous || sources.some(e => e.school_year_id !== previous.id) ||
      today < target.starts_on || today > target.ends_on) {
    return block("Vérifier les inscriptions hors année active. Seule l’année immédiatement précédente peut être examinée ici.");
  }
  if (!unique(sources.map(e => e.student_id)))
    return block("Plusieurs inscriptions actives concernent le même élève dans l’année précédente.");
  const existing = enrollments.filter(e => e.school_year_id === target.id);
  const enrolled = new Set(existing.map(e => e.student_id));
  if (sources.some(e => enrolled.has(e.student_id)))
    return block("Un élève concerné possède déjà un dossier dans l’année active. Rapprocher les dossiers sans en créer un autre.");
  if (!unique(existing.filter(e => e.status === "active").map(e => e.student_id)))
    return block("Le registre de l’année active contient un doublon. Vérifier les dossiers.");
  if (!unique(classes.map(c => c.id)) || classes.some(c => !validId(c.id) || !validId(c.name)) ||
      !unique(levels.map(l => l.id)) || levels.some(l => !Number.isSafeInteger(l.id) ||
        !validId(l.name) || !Number.isSafeInteger(l.order_index))) {
    return block("Le catalogue de classes ou de niveaux est incohérent.");
  }
  const byId = new Map(classes.map(c => [c.id, c]));
  const levelIds = new Set(levels.map(l => l.id));
  for (const e of sources) {
    const origin = byId.get(e.class_id);
    if (!origin || !inScope(origin, previous) || !levelIds.has(origin.level_id))
      return block("Vérifier la classe d’origine. Une classe officielle d’établissement relève de son propre circuit.");
  }
  return { kind: "recovery", previous, current: target, sources, protectedCount: existing.length,
    levels: [...levels].sort((a, b) => a.order_index - b.order_index), classes };
}

export type Line = {
  status: "pending" | "invalid" | "no-level" | "no-class" | "choose" | "projected";
  level: string | null; options: Group[]; message: string;
};
function inspectLine(review: Recovery, e: Registration, choice?: Choice): Line {
  const empty = { level: null, options: [] };
  const invalid: Line = { ...empty, status: "invalid", message: "Choix incompatible. Vérifier le dossier et la classe." };
  if (!choice || choice.decision === "pending") return choice?.classId ? invalid :
    { ...empty, status: "pending", message: "Une décision explicite est nécessaire pour ce dossier." };
  if (choice.decision === "leave") return choice.classId !== "" ? invalid :
    { ...empty, status: "projected", message: "Départ simulé. Aucune inscription à prévoir pour cet élève." };
  if (choice.decision !== "re_enroll" && choice.decision !== "repeat") return invalid;
  const origin = review.classes.find(c => c.id === e.class_id);
  const pos = review.levels.findIndex(l => l.id === origin?.level_id);
  // L'ordre du catalogue sert uniquement à proposer le niveau, jamais à prononcer le passage.
  const promotion = choice.decision === "re_enroll";
  const level = review.levels[pos + (promotion ? 1 : 0)];
  if (pos < 0 || !level || (promotion && !unique(review.levels.map(l => l.order_index))))
    return { ...empty, status: "no-level", message: "Progression à vérifier dans le catalogue des niveaux." };
  const options = review.classes.filter(c => inScope(c, review.current) && c.level_id === level.id);
  const context = { level: level.name, options };
  if (!options.length) return { ...context, status: "no-class",
    message: "Aucune classe compatible de " + level.name + " en " + review.current.name + ". Confirmer la division d’accueil." };
  if (!choice.classId) return { ...context, status: "choose", message: "Sélectionner une classe d’accueil pour la simulation." };
  if (!options.some(c => c.id === choice.classId)) return { ...context, status: "invalid", message: invalid.message };
  return { ...context, status: "projected", message: "Affectation simulée. Le contrôle du serveur reste nécessaire." };
}

export function simulateRecovery(review: Recovery, choices: ReadonlyMap<string, Choice>) {
  const lines = review.sources.map(row => ({
    row, ...inspectLine(review, row, choices.get(row.enrollment_id)),
  }));
  const outdated = choices.size !== lines.filter(l => choices.has(l.row.enrollment_id)).length;
  const pending = lines.filter(l => l.status !== "projected").length;
  const complete = !outdated && pending === 0 && lines.length > 0;
  const departures = lines.filter(l => choices.get(l.row.enrollment_id)?.decision === "leave").length;
  return {
    lines, pending, outdated, complete, canWrite: false as const,
    projection: complete ? {
      yearId: review.current.id, existingUnchanged: review.protectedCount,
      toClose: lines.length, newRegistrations: lines.length - departures, departures,
    } : null,
  };
}

export function countedRows<T>(result: { data: T[] | null; count: number | null; error: unknown }): T[] {
  if (result.error || !Array.isArray(result.data) || result.count !== result.data.length)
    throw new Error("Lecture incomplète du registre. Actualiser avant de poursuivre.");
  return result.data;
}
