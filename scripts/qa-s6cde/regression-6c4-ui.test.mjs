import {test} from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {instructionRelease, INSTRUCTION_RELEASED} from '../../src/features/school-life/lib/instructionRelease.ts';
const src=(p)=>fs.readFileSync(new URL('../../src/features/school-life/'+p,import.meta.url),'utf8');
const sandbox='https://onqlsvphmrqhelislpry.supabase.co',prod='https://anttmbhaphkhmkoqsofd.supabase.co';
for(const [name,url,b,c,expected] of [
 ['sandbox exact',sandbox,'true','true',true],['slash',sandbox+'/','true','true',true],['flag 6C absent',sandbox,'true',undefined,false],['flag 6B absent',sandbox,undefined,'true',false],['flag false',sandbox,'true','false',false],['production',prod,'true','true',false],['fake suffix',sandbox+'.example.invalid','true','true',false],['HTTP',sandbox.replace('https','http'),'true','true',false],['empty','',undefined,undefined,false]
])test('release — '+name,()=>assert.equal(instructionRelease(url,b,c),expected));
test('default off without build env',()=>assert.equal(INSTRUCTION_RELEASED,false));
const api=src('api/instructionApi.ts'),panel=src('components/IncidentCasePanel.tsx'),page=src('pages/IncidentsPage.tsx');
for(const rpc of ['schoolnet_s6c_get','schoolnet_s6c_command','schoolnet_s6c_decision_get','schoolnet_s6c_decision_command','schoolnet_s6c_appeal_get','schoolnet_s6c_appeal_command'])test('existing RPC '+rpc,()=>assert.ok(api.includes(rpc)));
test('RPC gated and exact case/version/operation IDs',()=>{assert.match(api,/if \(!INSTRUCTION_RELEASED\) throw/);assert.match(api,/p_incident_id:id,p_action:action,p_operation_id:operationId,p_expected_version:version/);});
test('no direct DB or storage or persisted client data',()=>assert.doesNotMatch(api+panel,/\.from\(|\.storage\.|localStorage|sessionStorage|service_role|s6c_catalog_control|s6c_review_control/));
test('role gates and legacy fallback',()=>{assert.match(page,/INSTRUCTION_RELEASED && !teacher && item.year_current/);assert.match(page,/!INSTRUCTION_RELEASED && !teacher && item.year_current/);});
test('only responsible permitted files',()=>{assert.match(panel,/instruction \|\| decision\?\.responsible\?listIncidentEvidence/);assert.match(panel,/data\.instruction \|\| data\.decision\?\.responsible \|\| data\.appeal\?\.responsible/);});
test('read failure never returns data except 42501 scoped absence',()=>{assert.match(api,/if\(accessDenied\(e\)\) return null; throw e/);assert.match(panel,/setData\(null\);setDraft\(null\);setError/);});
test('no client-side automatic sanction and regulation barrier',()=>{assert.match(panel,/Aucune sanction automatique/);assert.match(panel,/Aucun catalogue validé/);assert.match(panel,/La décision initiale n’a pas été remplacée/);});
test('authority and reviewer command controls',()=>{assert.match(panel,/decision\.authority_id===user\?\.id&&decision\.delegation_active/);assert.match(panel,/appeal\.reviewer_id===user\?\.id&&appeal\.mandate_active/);});
test('final decision locks instruction',()=>assert.match(panel,/Instruction figée/));

test("6.C production build only on exact production URL",()=>{assert.equal(instructionRelease(prod,undefined,undefined,true),true);assert.equal(instructionRelease(prod,undefined,undefined,false),false);assert.equal(instructionRelease(prod+".example.invalid","true","true",true),false);});
