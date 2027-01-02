import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import test from "node:test";

const read = (path) => readFileSync(path, "utf8");
const page = read("src/features/public/pages/GuidesPage.tsx");
const router = read("src/routes/router.tsx");
const dashboard = read("src/layouts/DashboardLayout.tsx");
const layout = read("src/layouts/PublicLayout.tsx");
const docs = [
  ["SCHOOLNET_V9_Guide_general_utilisation.pdf", "guide-general.jpg", "787dd3412093f396a78abea6ae701591a8d5b6a6ef1c7427e90f342cb77ad084"],
  ["SCHOOLNET_V9_Guide_gestion_etablissements.pdf", "guide-etablissements.jpg", "1767f63d11110130553b56eba8b187dc8e01c9bfaa420a5844f5dcbd6d7b28ae"],
];
test("both approved web editions have stable paths, intact PDF hashes and lightweight covers", () => {
  assert.match(page, /guideDirectory = "\/documents\/guides"/);
  for (const [filename, cover, hash] of docs) {
    assert.ok(page.includes(filename));
    assert.ok(page.includes(cover));
    const pdf = readFileSync("public/documents/guides/" + filename);
    assert.equal(pdf.subarray(0, 5).toString(), "%PDF-");
    assert.equal(createHash("sha256").update(pdf).digest("hex"), hash);
    assert.ok(pdf.length < 500_000);
    const image = readFileSync("public/documents/guides/" + cover);
    assert.equal(image.subarray(0, 2).toString("hex"), "ffd8");
    assert.ok(image.length < 80_000);
  }
});
test("PDF consultation and downloads are same-origin static files and accessible without CMS", () => {
  assert.match(page, /href=\{pdf\} target="_blank" rel="noopener noreferrer"/);
  assert.match(page, /href=\{pdf\} download=\{guide.filename\}/);
  assert.doesNotMatch(page, /supabase|fetch\(|useEffect|localStorage/);
  assert.match(read("vercel.json"), /"handle": "filesystem"/);
});
test("public navigation, footer and login link point to a public guides route", () => {
  assert.match(router, /path: "guides", element: <GuidesPage \/>/);
  assert.match(layout, /!items\.some\(\(item\) => item\.path === "\/guides"\)/);
  assert.match(layout, /path: "\/guides"/);
  assert.match(layout, /to="\/guides"/);
  assert.match(read("src/layouts/AuthLayout.tsx"), /to="\/guides"/);
});
test("all authenticated roles share the guides route without changing any protected role gate", () => {
  assert.match(router, /path: "guides", element: <GuidesPage inDashboard \/>/);
  assert.ok(router.indexOf('path: "guides", element: <GuidesPage inDashboard') < router.indexOf('allowed={["student"]}'));
  assert.match(dashboard, /pathname === "\/app\/guides"\) return true/);
  assert.match(dashboard, /to="\/app\/guides"/);
  for (const role of ["admin", "school_admin", "teacher", "parent", "student"]) {
    assert.ok(router.includes(`allowed={["${role}"]}`), role);
  }
});
