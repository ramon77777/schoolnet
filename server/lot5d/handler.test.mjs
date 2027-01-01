import test from 'node:test';
import assert from 'node:assert/strict';
import { createHandler } from './handler.mjs';

// Tests de contrat exclusivement locaux : Auth et PostgreSQL sont simulés.
const uid = n => `00000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const origin = 'https://schoolnet.example.invalid';
const authUrl = 'https://auth.example.invalid/auth/v1/user';
const claims = {sub:uid(1), session_id:uid(2), role:'authenticated', aud:'authenticated', exp:Math.floor(Date.now()/1000)+600};
const payload = {operation:uid(3), source:uid(4), student:uid(5), sourceYear:uid(6), sourceClass:uid(7), targetYear:uid(8), decision:'re_enroll', targetClass:uid(9), effectiveOn:'2026-12-17'};
const receipt = {operation:payload.operation, source:payload.source, target_year:payload.targetYear, decision:payload.decision, target_enrollment:uid(10), closed:1, new_registrations:1};
const token = (value=claims) => `fixture.${Buffer.from(JSON.stringify(value)).toString('base64url')}.signature`;
function request({body=payload, method='POST', requestOrigin=origin, path='/api/lot5d/recovery', authorization=`Bearer ${token()}`, type='application/json', length}={}) {
  const headers = {'origin':requestOrigin,'authorization':authorization,'content-type':type};
  if(length!==undefined) headers['content-length']=String(length);
  return new Request(origin+path,{method,headers,...(method==='GET'?{}:{body:typeof body==='string'?body:JSON.stringify(body)})});
}
function fixture(t,{enabled=true,user={id:claims.sub},status=200,dbError,rows=[{receipt}]}={}) {
  const auth = t.mock.method(globalThis,'fetch',async (url,options)=>{
    assert.equal(url,authUrl);
    assert.equal(options.redirect,'error');
    assert.equal(options.headers.apikey,'fixture-public-key');
    return new Response(JSON.stringify(user),{status});
  });
  const pool={query:t.mock.fn(async (...args)=>{if(dbError)throw Object.assign(new Error('private details'),{code:dbError});return {rows};})};
  return {auth,pool,handle:createHandler({enabled,origin,authUrl,anonKey:'fixture-public-key',pool})};
}
for(const [name,options,expected,enabled] of [
  ['flag fermé',{},404,false],['route étrangère',{path:'/api/other'},404,true],['GET refusé',{method:'GET'},405,true],
  ['origine étrangère',{requestOrigin:'https://other.example.invalid'},403,true],['type incorrect',{type:'text/plain'},415,true],
  ['taille annoncée excessive',{length:4097},413,true],['taille lue excessive',{body:'x'.repeat(4097)},413,true],
  ['sans bearer',{authorization:''},401,true],['JSON invalide',{body:'{'},422,true],['acteur fourni par client',{body:{...payload,actor:uid(1)}},422,true],
  ['date impossible',{body:{...payload,effectiveOn:'2026-02-30'}},422,true],['départ incohérent',{body:{...payload,decision:'leave'}},422,true],
]) test(name,async t=>{const {handle,auth,pool}=fixture(t,{enabled});const result=await handle(request(options));assert.equal(result.status,expected);assert.equal(result.headers.get('cache-control'),'no-store');assert.equal(auth.mock.callCount(),0);assert.equal(pool.query.mock.callCount(),0);});
for(const [name,options,fixtureOptions,expected] of [
  ['session refusée',{}, {status:401},401],['Auth indisponible',{}, {status:503},503],
  ['identité incohérente',{}, {user:{id:uid(11)}},401],['identité nulle',{}, {user:null},401],
  ['claims nuls',{authorization:'Bearer '+token(null)}, {},401],
  ['session expirée',{authorization:'Bearer '+token({...claims,exp:1})}, {},401],
  ['rôle non authentifié',{authorization:'Bearer '+token({...claims,role:'service_role'})}, {},401],
  ['utilisateur anonyme',{}, {user:{id:claims.sub,is_anonymous:true}},401],
]) test(name,async t=>{const {handle,auth,pool}=fixture(t,fixtureOptions);assert.equal((await handle(request(options))).status,expected);assert.equal(auth.mock.callCount(),1);assert.equal(pool.query.mock.callCount(),0);});
test('appel paramétré de la fonction privée et reçu sans cache',async t=>{const {handle,pool}=fixture(t);const result=await handle(request());assert.equal(result.status,200);assert.deepEqual(await result.json(),receipt);const [sql,params]=pool.query.mock.calls[0].arguments;assert.match(sql,/^SELECT schoolnet_private\.recover_lot5d_release\(/);assert.deepEqual(params,[claims.sub,claims.session_id,claims.exp,payload.operation,payload.source,payload.student,payload.sourceYear,payload.sourceClass,payload.targetYear,payload.decision,payload.targetClass,payload.effectiveOn]);assert.equal(pool.query.mock.callCount(),1);assert.equal(result.headers.get('cache-control'),'no-store');});
for(const [code,expected] of [['P0401',401],['42501',403],['23505',409],['22023',422],['XX000',503]]) test(`erreur SQL ${code} sans fuite`,async t=>{const {handle,pool}=fixture(t,{dbError:code});const result=await handle(request());assert.equal(result.status,expected);assert.doesNotMatch(await result.text(),/private details/);assert.equal(pool.query.mock.callCount(),1);});
test('aucun reçu DB : échec fermé',async t=>{const {handle}=fixture(t,{rows:[]});assert.equal((await handle(request())).status,503);});
