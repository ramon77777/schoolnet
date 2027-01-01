import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { schoolnetOfferProposals, isSafeOfferPath } from '../../src/features/admin/lib/schoolnetOfferProposals.ts';
import { buildContentSeed } from '../../scripts/prepare-schoolnet-sg9-content.mjs';
const packet = JSON.parse(readFileSync(new URL('../../content/schoolnet-opening-sg9.json', import.meta.url), 'utf8'));

test('The reviewed packet covers the five affected public pages without HTML', () => {
  assert.deepEqual(packet.pages.map(p => p.slug), ['aide-inscription','conditions-utilisation','confidentialite','contact','tarifs']);
  for (const page of packet.pages) {
    assert.notDeepEqual(page.before, page.after);
    assert.ok(page.after.title && page.after.intro && page.after.body);
    assert.doesNotMatch(JSON.stringify(page.after), /<\/?(?:script|iframe|img|a)\b/i);
  }
});
test('Offer models name a useful non-payment destination and keep the agreed capacities', () => {
  for (const offer of schoolnetOfferProposals) {
    assert.ok(offer.ctaLabel);
    assert.ok(isSafeOfferPath(offer.ctaPath));
    if (offer.amount > 0) {
      assert.equal(offer.ctaPath, '/aide-inscription');
      assert.equal(offer.months, 1);
      assert.equal(offer.maxLearners, offer.audience === 'family' ? 3 : 1);
    }
  }
});
test('Seed source is reproducible and rejects an embedded SQL delimiter', () => {
  assert.equal(buildContentSeed(packet), readFileSync(new URL('../../supabase/seeds/sg9_texts_offers.sql', import.meta.url), 'utf8'));
  assert.throws(() => buildContentSeed({ ...packet, unsafe:'$sg9_packet$' }), /delimiter/);
  assert.throws(() => buildContentSeed({ ...packet, unsafe:'$sg9_apply$' }), /delimiter/);
});
