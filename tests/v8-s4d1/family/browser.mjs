import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { resolve, join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { build } from 'esbuild';

const dir = mkdtempSync(join(tmpdir(), 's4d1-'));
try {
  const fixture = resolve('tests/v8-s4d1/family/browser.fixture.mjs');
  // Bundle the production components with a local, read-only Supabase replacement.
  await build({
    alias:{'@/lib/supabaseClient':fixture,'@/lib/auth/AuthProvider':fixture,'@':resolve('src')},
    bundle:true, platform:'browser', jsx:'automatic', outfile:join(dir,'ui.js'),
    define:{'process.env.NODE_ENV':'"production"'},
    plugins:[{name:'unused-preferences',setup(b){
      b.onResolve({filter:/NotificationPreferencesPanel$/},()=>({path:'preferences',namespace:'fixture'}));
      b.onLoad({filter:/.*/,namespace:'fixture'},()=>({contents:'export default function Panel(){return null}'}));
    }}],
    stdin:{resolveDir:process.cwd(),loader:'jsx',contents:`
      import { createRoot } from 'react-dom/client';
      import { MemoryRouter, useLocation } from 'react-router-dom';
      import Home from '@/features/parent/pages/ParentHome';
      import Children from '@/features/parent/pages/ParentChildren';
      import Parent from '@/features/parent/pages/ParentAttendance';
      import Student from '@/features/student/pages/StudentAttendance';
      import Notifications from '@/features/notifications/pages/NotificationsPage';
      function Path(){return <output>{useLocation().pathname}</output>}
      const screens = location.hash==='#student'? <section id="student"><Student/></section> :
        location.hash==='#teacher'? null : <>
          <section id="home"><Home/></section><section id="children"><Children/></section>
          <section id="parent"><Parent/></section></>;
      createRoot(document.getElementById('app')).render(<MemoryRouter>
        {screens}{location.hash!=='#student' && <aside><Notifications/></aside>}<Path/>
      </MemoryRouter>);
      setTimeout(()=>{
        const filter=document.querySelector('aside option[value="attendance"]')?.parentElement;
        if(filter){filter.value='attendance';filter.dispatchEvent(new Event('change',{bubbles:true}));}
      },500);
      setTimeout(()=>{
        const item=document.querySelector('aside article');
        if(item?.innerText.includes('Présences et retards')) item.querySelector('button')?.click();
      },1000);
      setTimeout(()=>{
        for (const el of document.querySelectorAll('#home,#children,#parent,#student')) {
          const t=el.innerText;
          const history=['parent','student'].includes(el.id);
          el.dataset.ok=String(t.includes('6e A') && !t.includes('Classe non renseignée')
            && (history ? t.includes('Français – 6e A') && t.includes('Accepté') && t.includes('Retard')
                        : t.includes('Apprenant QA')));
        }
      },1500);
    `},
  });
  const path=join(dir,'test.html');
  writeFileSync(path,'<!doctype html><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src \'none\'; script-src \'self\'; style-src \'unsafe-inline\'"><body><main id="app"></main><script src="ui.js"></script>');
  for(const role of ['parent','student','teacher']){
    const dom=execFileSync('google-chrome',[
      '--headless','--disable-gpu','--disable-background-networking','--no-first-run',
      '--user-data-dir='+join(dir,role),'--virtual-time-budget=4000','--dump-dom',
      pathToFileURL(path).href+'#'+role,
    ],{encoding:'utf8',timeout:30000,stdio:['ignore','pipe','pipe']});
    const summary=dom.replace(/<[^>]*>/g,' ').replace(/\s+/g,' ').slice(0,1700);
    for(const id of role==='parent'?['home','children','parent']:role==='student'?['student']:[]){
      assert.ok(dom.includes('id="'+id+'" data-ok="true"'),id+' '+summary);
      console.log('PASS Chrome',id);
    }
    if(role!=='student'){
      assert.ok(dom.includes('data-filter="event_key.like.attendance:%,event_key.like.schoolnet_v2_attendance:%"') && dom.includes('<output>/app/'+role+'/attendance</output>'),role+' '+summary);
      console.log('PASS Chrome notification filter and link',role);
    }
  }
} finally { rmSync(dir,{recursive:true,force:true}); }
