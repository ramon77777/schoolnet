/**
 * SCHOOLNET V8 — S4-D.3. Maquette statique et fictive, jamais un bulletin valide.
 * This file MUST NOT import any database, auth, storage or remote API client.
 * Subjects shown here are illustrations, NOT the CI official curriculum.
 */
export type SpecimenVariant = "complete" | "incomplete";

export type SpecimenSubject = Readonly<{
  id: string;
  name: string;
  coefficient: number;
  averageOn20: number | null;
  appreciation: string;
}>;

export type SpecimenTotals = Readonly<{
  totalCoefficient: number;
  weightedPoints: number | null;
  averageOn20: number | null;
  missingSubjects: number;
}>;

const EXAMPLE_SUBJECTS: readonly SpecimenSubject[] = [
  { id: "french", name: "Français", coefficient: 4, averageOn20: 13.25,
    appreciation: "Travail sérieux et régulier." },
  { id: "mathematics", name: "Mathématiques", coefficient: 4, averageOn20: 14.5,
    appreciation: "Bonne progression." },
  { id: "english", name: "Anglais", coefficient: 2, averageOn20: 12,
    appreciation: "Participation à encourager." },
  { id: "history", name: "Histoire – Géographie", coefficient: 2, averageOn20: 13.25,
    appreciation: "Ensemble satisfaisant." },
  { id: "science", name: "Sciences de la vie et de la Terre", coefficient: 2, averageOn20: 14,
    appreciation: "Bonne maîtrise." },
  { id: "civics", name: "Éducation civique (exemple)", coefficient: 1, averageOn20: 16,
    appreciation: "Très bon engagement." },
  { id: "sport", name: "Éducation physique", coefficient: 1, averageOn20: 15,
    appreciation: "Très bonne participation." },
  { id: "arts", name: "Arts (exemple)", coefficient: 1, averageOn20: 14,
    appreciation: "Travail appliqué." },
] as const;

export const SPECIMEN_IDENTITY = Object.freeze({
  school: "Établissement Démonstration SCHOOLNET",
  schoolCode: "DEMO-SCH-001",
  schoolLocation: "Localité fictive",
  schoolYear: "2026–2027",
  className: "6e A — exemple",
  learner: "Élève fictif n° 001",
  registration: "DEMO-0001",
  period: "Premier trimestre",
  classSize: "35 (simulation)",
});

export function specimenSubjects(variant: SpecimenVariant): readonly SpecimenSubject[] {
  return EXAMPLE_SUBJECTS.map(subject =>
    variant === "incomplete" && subject.id === "mathematics"
      ? { ...subject, averageOn20: null,
          appreciation: "Résultat non disponible (démonstration)." }
      : { ...subject },
  );
}

export function specimenSubjectPoints(subject: SpecimenSubject): number | null {
  return subject.averageOn20 === null
    ? null : subject.averageOn20 * subject.coefficient;
}

export function specimenTotals(subjects: readonly SpecimenSubject[]): SpecimenTotals {
  const valid = subjects.every(subject =>
    Number.isFinite(subject.coefficient) &&
    subject.coefficient > 0 &&
    (subject.averageOn20 === null ||
      (Number.isFinite(subject.averageOn20) &&
        subject.averageOn20 >= 0 && subject.averageOn20 <= 20)),
  );
  if (!valid || subjects.length === 0) {
    throw new Error("Notes ou coefficients fictifs invalides.");
  }
  const totalCoefficient = subjects.reduce((sum, subject) =>
    sum + subject.coefficient, 0);
  const missingSubjects = subjects.filter(subject => subject.averageOn20 === null).length;
  if (missingSubjects > 0) {
    return { totalCoefficient, weightedPoints: null,
      averageOn20: null, missingSubjects };
  }
  const weightedPoints = subjects.reduce((sum, subject) =>
    sum + (specimenSubjectPoints(subject) ?? 0), 0);
  return { totalCoefficient, weightedPoints,
    averageOn20: weightedPoints / totalCoefficient, missingSubjects };
}

export function displaySpecimenNumber(value: number | null): string {
  return value === null
    ? "—" : new Intl.NumberFormat("fr-FR", {
      minimumFractionDigits: 2, maximumFractionDigits: 2,
    }).format(value);
}
