import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  SPECIMEN_IDENTITY, specimenSubjects, specimenTotals,
  specimenSubjectPoints, displaySpecimenNumber,
} from "../src/features/schools/lib/schoolOfficialReportSpecimen.ts";

const source = (path) => readFileSync(new URL("../" + path, import.meta.url), "utf8");

test("S4-D.3 specimen: every identity and displayed grade is explicitly fictional", () => {
  assert.match(SPECIMEN_IDENTITY.school, /Démonstration/);
  assert.match(SPECIMEN_IDENTITY.learner, /fictif/i);
  assert.match(SPECIMEN_IDENTITY.registration, /^DEMO-/);
  assert.match(SPECIMEN_IDENTITY.schoolCode, /^DEMO-/);
  const rows = specimenSubjects("complete");
  assert.equal(rows.length, 8);
  assert.ok(rows.every(row => row.coefficient > 0 &&
    row.averageOn20 !== null && row.averageOn20 >= 0 && row.averageOn20 <= 20));
});

test("S4-D.3 specimen: mathematically consistent illustrative average (no hidden rounding in sums)", () => {
  const totals = specimenTotals(specimenSubjects("complete"));
  assert.equal(totals.totalCoefficient, 17);
  assert.equal(totals.weightedPoints, 234.5);
  assert.equal(Number(totals.averageOn20.toFixed(2)), 13.79);
  assert.equal(totals.missingSubjects, 0);
  assert.equal(displaySpecimenNumber(totals.averageOn20), "13,79");
  assert.equal(specimenSubjectPoints(specimenSubjects("complete")[0]), 53);
});

test("S4-D.3 specimen: missing average cannot be silently replaced by zero", () => {
  const result = specimenTotals(specimenSubjects("incomplete"));
  assert.equal(result.missingSubjects, 1);
  assert.equal(result.totalCoefficient, 17);
  assert.equal(result.weightedPoints, null);
  assert.equal(result.averageOn20, null);
  assert.equal(displaySpecimenNumber(result.averageOn20), "—");
  const missing = specimenSubjects("incomplete").find(s => s.id === "mathematics");
  assert.equal(missing.averageOn20, null);
  assert.equal(specimenSubjectPoints(missing), null);
  assert.equal(specimenSubjects("complete").find(s => s.id === "mathematics").averageOn20, 14.5);
});

test("S4-D.3 specimen: a valid published zero in a fictional fixture stays zero", () => {
  const row = { id: "zero", name: "Exemple zéro", coefficient: 2,
    averageOn20: 0, appreciation: "Fictif" };
  const result = specimenTotals([row]);
  assert.equal(result.averageOn20, 0);
  assert.equal(result.weightedPoints, 0);
  assert.equal(result.missingSubjects, 0);
  assert.equal(displaySpecimenNumber(0), "0,00");
});

test("S4-D.3 specimen: invalid grades and coefficients are rejected", () => {
  const row = { id: "bad", name: "Fictif", coefficient: 1,
    averageOn20: 10, appreciation: "Fictif" };
  for (const broken of [
    { ...row, averageOn20: -1 },
    { ...row, averageOn20: 21 },
    { ...row, averageOn20: Number.NaN },
    { ...row, coefficient: 0 },
    { ...row, coefficient: -1 },
    { ...row, coefficient: Number.POSITIVE_INFINITY },
  ]) assert.throws(() => specimenTotals([broken]));
  assert.throws(() => specimenTotals([]));
});

test("S4-D.3 specimen: page contains responsive report table, mobile cards, no signing or issuance", () => {
  const page = source("src/features/schools/pages/LocalSchoolOfficialReportSpecimen.tsx");
  assert.match(page, /SPÉCIMEN/);
  assert.match(page, /NON OFFICIEL/);
  assert.match(page, /<table/);
  assert.match(page, /md:hidden/);
  assert.match(page, /hidden overflow-x-auto/);
  assert.match(page, /Matière manquante/);
  assert.match(page, /Non calculable/);
  assert.match(page, /Rang.*Non défini/);
  assert.match(page, /SignatureSpace label="Professeur principal"/);
  assert.match(page, /SignatureSpace label="Direction de l'établissement"/);
  assert.match(page, /SignatureSpace label="Parent \/ tuteur"/);
  assert.doesNotMatch(page, /window\.print|print\(|html2pdf|jspdf|pdfmake|signaturePad/i);
  assert.doesNotMatch(page, /\.insert\(|\.upsert\(|\.update\(|\.delete\(/);
});

test("S4-D.3 specimen: no database, auth records, RLS or real student information is queried", () => {
  const model = source("src/features/schools/lib/schoolOfficialReportSpecimen.ts");
  const page = source("src/features/schools/pages/LocalSchoolOfficialReportSpecimen.tsx");
  const all = model + "\n" + page;
  assert.doesNotMatch(all, /from\s+["'].*(?:supabase|schoolOfficialGeneralAverages|reportCardsApi|student.*Api)/i);
  assert.doesNotMatch(all, /supabase\.|fetch\(|axios\.|\.rpc\(|\.from\(/);
  assert.doesNotMatch(all, /localStorage|sessionStorage|navigator\.clipboard/i);
  assert.match(page, /Cette page ne génère, ne signe et ne publie aucun bulletin/);
});

test("S4-D.3 specimen: available only inside existing school_admin route", () => {
  const router = source("src/routes/router.tsx");
  const layout = source("src/layouts/DashboardLayout.tsx");
  const readiness = source("src/features/schools/pages/LocalSchoolOfficialReportReadiness.tsx");
  const dashboard = source("src/features/schools/pages/LocalSchoolDashboard.tsx");
  assert.match(router, /element: <RoleGate allowed=\{\["school_admin"\]\} \/>/);
  assert.match(router, /path: "school\/report-specimen", element: <LocalSchoolOfficialReportSpecimen \/>/);
  assert.match(layout, /user\.role === "school_admin"/);
  assert.match(layout, /to="\/app\/school\/report-specimen"/);
  assert.match(readiness, /to="\/app\/school\/report-specimen"/);
  assert.match(dashboard, /to="\/app\/school\/report-specimen"/);
});
