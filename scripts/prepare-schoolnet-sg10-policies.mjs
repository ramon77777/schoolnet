// Reuse SG-9's transactional CMS writer. No pricing, payment or retention engine.
import { readFileSync } from 'node:fs';
import { buildContentSeed } from './prepare-schoolnet-sg9-content.mjs';

export function buildOperatingPoliciesSeed(packet) {
  if (!Array.isArray(packet.pages) || packet.offers?.length) throw new Error('Page-only policy packet required');
  return buildContentSeed({ pages: packet.pages, offers: [] }, [])
    .replace('-- SG-9: reviewed public copy and three hidden offer drafts. No enrollment writes.',
      '-- SG-10: proposed operating policies. Page text only; no pricing or business data writes.');
}

if (process.argv[1] && import.meta.url === new URL(process.argv[1], 'file:').href) {
  const packet = JSON.parse(readFileSync(new URL('../content/schoolnet-operating-policies-sg10.json', import.meta.url), 'utf8'));
  process.stdout.write(buildOperatingPoliciesSeed(packet));
}
