import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync,readdirSync} from 'node:fs';
import {bundledLibraryResource, resolveLibraryResource} from '../../src/features/public/lib/bundledLibraryResources.ts';
const dir=new URL('../../public/documents/bibliotheque/',import.meta.url);
const samples=[
 ["e2975cb8-3b6d-425f-9c90-63f07bd37ba8","fiches-francais-cm2"],
 ["9b4ab0c4-6ec6-4317-b819-14ed056eab68","francais-comprehension-6e"],
 ["0d438ba9-991a-4920-b85b-e3b0b348a57a","mathematiques-exercices-6e"],
 ["8d7ddc7c-c200-4d1c-81cf-cda0f3ca69c2","methode-travail-scolaire"],
 ["879a0119-c1a9-45bd-941b-6305ba296846","revisions-mathematiques-cm2"],
 ["c701cb55-7654-480b-90bc-8cc363b40d8d","sciences-decouverte-vivant-5e"],
];
for(const [id,slug] of samples) test("PDF original livré : "+slug,()=>{
 const item={id,slug,file_url:null,external_url:null,is_visible:true};
 assert.equal(resolveLibraryResource(item),'/documents/bibliotheque/'+slug+'.pdf');
 const data=readFileSync(new URL(slug+'.pdf',dir));
 assert.equal(data.subarray(0,5).toString(),'%PDF-');
 assert.ok(data.length>10000&&data.length<250000);
 assert.equal(resolveLibraryResource({...item,file_url:'https://example.invalid/replacement.pdf'}),'https://example.invalid/replacement.pdf');
 assert.equal(resolveLibraryResource({...item,external_url:'https://example.invalid/resource'}),'https://example.invalid/resource');
 assert.equal(resolveLibraryResource({...item,is_visible:false}),'');
 assert.equal(bundledLibraryResource({...item,slug:'other'}),'');
});
test('Les autres fiches ne sont pas substituées et six fichiers uniques sont livrés',()=>{
 assert.equal(resolveLibraryResource({id:'other',slug:samples[0][1],file_url:null,external_url:null}),'');
 assert.equal(readdirSync(dir).filter(f=>f.endsWith('.pdf')).length,6);
});
