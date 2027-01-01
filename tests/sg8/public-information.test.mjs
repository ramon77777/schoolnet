import { test } from 'node:test';
import assert from 'node:assert/strict';
import { getContactHref, isExampleContact } from '../../src/features/public/lib/contactDetails.ts';
import { splitInformationSections } from '../../src/features/public/lib/informationPages.ts';

const contact = (item_type, value, href = null) => ({ item_type, value, href });
test('Example contact details cannot open an email or a phone call, even with a manual link', () => {
  for (const item of [contact('email', 'assistance@schoolnet.example'), contact('email', 'ASSISTANCE@schoolnet.example', 'mailto:ASSISTANCE@schoolnet.example'), contact('phone', '+225 00 00 00 00 00'), contact('phone', '0000000000', 'tel:0000000000')]) {
    assert.equal(isExampleContact(item), true);
    assert.equal(getContactHref(item), null);
  }
});
test('Replacing an example with official details restores automatic links', () => {
  assert.equal(getContactHref(contact('email', ' assistance@schoolnet.test ')), 'mailto:assistance@schoolnet.test');
  assert.equal(isExampleContact(contact('email', 'assistance@schoolnet.test')), false);
  assert.equal(getContactHref(contact('phone', '+225 01 23 45 67 89')), 'tel:+2250123456789');
});
test('Missing details stay non-clickable while explicit informational links are preserved', () => {
  for (const value of ['', ' ', 'À renseigner', ' à renseigner ']) assert.equal(getContactHref(contact('email', value)), null);
  assert.equal(getContactHref(contact('address', 'Adresse du service', '/contact')), '/contact');
  assert.equal(getContactHref(contact('phone', 'À renseigner')), null);
});
test('A forgotten example URL remains disabled after the displayed email changes', () => {
  assert.equal(getContactHref(contact('email', 'official@schoolnet.test', 'mailto:old@schoolnet.example?subject=Help')), null);
});
test('CMS information sections preserve introductions, paragraphs and Windows newlines', () => {
  assert.deepEqual(splitInformationSections('Introduction\r\n\r\n## Première partie\r\nLigne 1\r\n\r\nLigne 2\r\n## Seconde partie\r\nTexte'), [
    { title: null, text: 'Introduction' }, { title: 'Première partie', text: 'Ligne 1\n\nLigne 2' }, { title: 'Seconde partie', text: 'Texte' },
  ]);
  assert.deepEqual(splitInformationSections(null), []);
});
test('CMS markup remains literal text for React escaping', () => {
  assert.deepEqual(splitInformationSections('## <img src=x onerror=alert(1)>\n<script>alert(2)</script>'), [{ title: '<img src=x onerror=alert(1)>', text: '<script>alert(2)</script>' }]);
});
