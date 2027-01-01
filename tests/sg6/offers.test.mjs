import {test} from 'node:test';
import assert from 'node:assert/strict';
import {schoolnetOfferProposals,isSafeOfferPath} from '../../src/features/admin/lib/schoolnetOfferProposals.ts';
test('Suggested offers have distinct stable codes and FCFA starting prices',()=>{
 assert.equal(new Set(schoolnetOfferProposals.map(p=>p.slug)).size,schoolnetOfferProposals.length);
 assert.deepEqual(schoolnetOfferProposals.map(p=>p.amount),[0,5000,10000,25000,null]);
 assert.equal(schoolnetOfferProposals.find(p=>p.audience==='family').maxLearners,3);
});
test('Offer buttons accept internal routes and ordinary HTTP(S) URLs',()=>{
 for(const path of ['/','/contact','/inscription?source=offre','https://schoolnet.example/contact','http://example.com'])assert.equal(isSafeOfferPath(path),true,path);
});
test('Offer buttons reject script schemes, network paths, credentials and control characters',()=>{
 for(const path of ['javascript:alert(1)','data:text/html,hi','//example.com','/\\example.com','https://a:b@example.com',' https://example.com','/path\nnext','file:///etc/passwd'])assert.equal(isSafeOfferPath(path),false,path);
});
