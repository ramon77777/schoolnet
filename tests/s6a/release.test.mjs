import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
const read = path => readFileSync(new URL("../../" + path, import.meta.url), "utf8");
const release = read("src/features/school-life/lib/schoolLifeRelease.ts");
const production = "https://anttmbhaphkhmkoqsofd.supabase.co";
const sandbox = "https://onqlsvphmrqhelislpry.supabase.co";
async function enabled(url, prod, requested) {
  const source = release.replaceAll("import.meta.env", JSON.stringify({
    VITE_SUPABASE_URL: url, PROD: prod, VITE_SCHOOLNET_S6A_ENABLED: requested,
  }));
  return (await import("data:text/javascript;base64," + Buffer.from(source).toString("base64"))).SCHOOL_LIFE_RELEASED;
}
for (const [name, url, prod, flag, expected] of [
  ["production exact", production, true, undefined, true],
  ["production local dev blocked", production, false, "true", false],
  ["production trailing slash", production + "/", true, undefined, true],
  ["sandbox opt-in", sandbox, false, "true", true],
  ["sandbox disabled by default", sandbox, true, undefined, false],
  ["other project blocked", "https://other.supabase.co", true, "true", false],
  ["missing project blocked", undefined, true, "true", false],
]) test(name, async () => assert.equal(await enabled(url, prod, flag), expected));
test("observation menus only in teacher and school administration, not demo", () => {
  const menu = read("src/layouts/DashboardLayout.tsx");
  const matches = [...menu.matchAll(/user\.role === "([^"]+)" && \(/g)];
  const result = [];
  for (let i = 0; i < matches.length; i++) {
    const section = menu.slice(matches[i].index, matches[i+1]?.index ?? menu.length);
    for (const m of section.matchAll(/SCHOOL_LIFE_RELEASED && !user\.isDemo && <NavLink[^\n]+to="([^"]+\/observations)"/g))
      result.push([matches[i][1], m[1]]);
  }
  assert.deepEqual(result, [["teacher", "/app/teacher/observations"], ["school_admin", "/app/school/observations"]]);
  assert.equal((menu.match(/\/observations"/g) ?? []).length, 2);
});
test("R2.5 remains explicitly false", () => {
  assert.match(read("src/features/official-documents/lib/r25PublicationRelease.ts"), /SCHOOLNET_R25_RELEASED:\s*boolean\s*=\s*false/);
});
