// No network client or session. The parent's legacy child_ids are deliberately empty.
const teacher = location.hash === '#teacher';
const student = location.hash === '#student';
const user = { id: teacher ? 't' : student ? 's' : 'p', role: teacher ? 'teacher' : student ? 'student' : 'parent' };
const profile = { id:'s', role:'student', full_name:'Apprenant QA' };
const tables = {
  parent_links: [{parent_id:'p',student_id:'s'}],
  profiles: [{id:'p',role:'parent',child_ids:[]},profile],
  class_students: [], classes: [], courses: [], course_enrollments: [],
  attendance_records: [{id:'mark',session_id:'call',student_id:'s',status:'late',minutes_late:5,marked_at:'2026-12-01T08:05:00Z'}],
  attendance_sessions: [{id:'call',class_id:'c',course_id:'co',teacher_id:'t',session_date:'2026-12-01',status:'closed',starts_at:'08:00',ends_at:'09:00'}],
  attendance_justifications: [{id:'j',attendance_record_id:'mark',submitted_by:'p',reason:'QA',status:'approved',created_at:'2026-12-01T10:00:00Z'}],
  notifications: [{
    id:'n', user_id:user.id, is_read:true, type:'info', created_at:'2026-12-01T10:00:00Z',
    title:teacher?'Justificatif à examiner':'Justificatif accepté',
    event_key:teacher?'attendance:justification:submitted':'attendance:justification:reviewed',
    action_url:teacher?'/app/teacher/attendance':'/app/parent/attendance',
  }],
};
export const useAuth = () => ({user,loading:false});
export const supabase = {
  auth: {getUser:async()=>({data:{user},error:null})},
  channel:()=>({on:()=>({subscribe:()=>({})})}),removeChannel:()=>{},
  from(table) {
    if (!(table in tables)) throw Error('Unexpected table '+table);
    let data=tables[table];
    return {
      select(){return this;}, order(){return this;}, range(){return this;},
      eq(k,v){data=data.filter(r=>r[k]===v);return this;},
      in(k,ids){data=data.filter(r=>ids.includes(r[k]));return this;},
      like(k,v){data=data.filter(r=>r[k].startsWith(v.slice(0,-1)));document.body.dataset.filter=v;return this;},
      or(expr){
        // Simulate the exact PostgREST OR grammar for both attendance families.
        if(table!=='notifications' || expr!=='event_key.like.attendance:%,event_key.like.schoolnet_v2_attendance:%') throw Error('Unexpected OR '+expr);
        data=data.filter(r=>['attendance:','schoolnet_v2_attendance:'].some(prefix=>r.event_key?.startsWith(prefix)));
        document.body.dataset.filter=expr;return this;
      },
      maybeSingle(){return Promise.resolve({data:data[0]??null,error:null});},
      then(resolve){resolve({data,error:null,count:data.length});},
    };
  },
  async rpc(name,args) {
    if(name!=='schoolnet_family_attendance_labels' || Object.keys(args).join()!=='p_record_ids') throw Error('Unexpected RPC');
    return {error:null,data:{
      classes:[{studentId:'s',className:'6e A'}],
      records:args.p_record_ids.includes('mark')?[{recordId:'mark',className:'6e A',courseTitle:'Français – 6e A'}]:[],
    }};
  },
};
