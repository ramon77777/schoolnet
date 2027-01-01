import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { buildOperatingPoliciesSeed } from '../../scripts/prepare-schoolnet-sg10-policies.mjs';
import { operatingPolicyPages, splitInformationSections } from '../../src/features/public/lib/informationPages.ts';

const packet = JSON.parse(readFileSync(new URL('../../content/schoolnet-operating-policies-sg10.json', import.meta.url), 'utf8'));
const page = slug => packet.pages.find(p => p.slug === slug).after;

test('Payment and cancellation are explicit proposals without fictitious payment credentials', () => {
  const terms = page('conditions-utilisation');
  assert.match(terms.intro, /Propositions/);
  for (const value of ['Mobile Money', 'virement bancaire', 'avant son démarrage', 'remboursement intégral', 'jours calendaires non commencés', '10 jours ouvrés', 'délai obligatoire']) assert.ok(terms.body.includes(value), value);
  assert.doesNotMatch(terms.body, /IBAN\s*[:=]|code marchand\s*[:=]|https?:\/\/(?:pay|checkout)\b/i);
});
test('Retention separates proposed targets, accounting records and official school archives', () => {
  const privacy = page('confidentialite');
  assert.match(privacy.intro, /cibles sont à valider/);
  for (const value of ['6 mois','24 mois','12 mois','90 jours','30 jours','10 ans','hors du barème général','aucun effacement','inscriptions et dossiers actuels restent inchangés']) assert.ok(privacy.body.toLowerCase().includes(value.toLowerCase()), value);
  assert.ok(splitInformationSections(privacy.body).length > 7);
});
test('The dedicated editor targets exactly the two policy pages', () => {
  assert.deepEqual([...operatingPolicyPages], ['conditions-utilisation','confidentialite']);
  assert.equal(packet.offers.length, 0);
  assert.equal(packet.pages.length, 4);
  for (const p of packet.pages) assert.notDeepEqual(p.before, p.after);
});
test('The page-only seed is reproducible and refuses pricing edits or unsafe delimiters', () => {
  assert.equal(buildOperatingPoliciesSeed(packet), readFileSync(new URL('../../supabase/seeds/sg10_operating_policies.sql', import.meta.url), 'utf8'));
  assert.throws(() => buildOperatingPoliciesSeed({ ...packet, offers:[{slug:'unexpected'}] }), /Page-only/);
  assert.throws(() => buildOperatingPoliciesSeed({ ...packet, pages:[{ body:'$sg9_apply$' }] }), /delimiter/);
});
