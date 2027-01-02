import test from 'node:test';
import assert from 'node:assert/strict';
import {completeLogout} from '../../src/lib/auth/completeLogout.ts';

test('real logout leaves the UI in place until the SDK finishes', async () => {
  const calls=[];
  let resolve;
  const pending=new Promise(r=>{resolve=r});
  const operation=completeLogout({isDemo:false,signOut:()=>{calls.push('start');return pending},clearLocal:()=>calls.push('clear'),goToLogin:()=>calls.push('login')});
  assert.deepEqual(calls,['start']);
  resolve({error:null});
  await operation;
  assert.deepEqual(calls,['start','clear','login']);
});
test('failed SDK logout never claims success or navigates', async () => {
  const error=new Error('network');
  await assert.rejects(completeLogout({isDemo:false,signOut:async()=>({error}),clearLocal:()=>assert.fail('clear'),goToLogin:()=>assert.fail('navigate')}), error);
});
test('explicit demo logout does not require a real SDK session', async () => {
  const calls=[];
  await completeLogout({isDemo:true,signOut:()=>assert.fail('SDK'),clearLocal:()=>calls.push('clear'),goToLogin:()=>calls.push('login')});
  assert.deepEqual(calls,['clear','login']);
});
