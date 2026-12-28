// Isolated, read-only browser fixture, no real network or identities.
const mode = location.hash.slice(1);
const user = { id: "user-A", role: "school_admin", isDemo: mode === "demo" };
const school = { id:"A",code:"SCH-A",name:"École A",contact_email:null,status:"active" };
const foreign = { id:"B",code:"SCH-B",name:"École B INTERDITE",contact_email:"forbidden@example.invalid",status:"active" };
const log = [];
function record(value) { log.push(value); document.body.dataset.calls=log.join("|"); }
export const useAuth = () => ({ user, loading:false });
export const supabase = {
  rpc(name,args) {
    record(name + ":" + args.p_school_id);
    if (name !== "schoolnet_school_class_catalog" || args.p_school_id !== "A") throw Error("Unexpected RPC");
    if (mode === "denied") return Promise.resolve({ data:null,error:{code:"42501"} });
    return Promise.resolve({ error:null,data:{ school_id:mode==="wrong"?"B":"A",levels:[{id:1,name:"6e",order_index:1}],school_years:[{id:"Y",name:"2026-2027",starts_on:"2026-09-01",is_current:true}] } });
  },
  from(table) {
    record(table);
    let filters=[],fields="",head=false,max=Infinity;
    const self = {
      select(value,options) { fields=value;head=Boolean(options?.head);return self; },
      eq(key,value) { filters.push(row=>row[key]===value);return self; },
      is(key,value) { filters.push(row=>row[key]===value);return self; },
      in(key,values) { filters.push(row=>values.includes(row[key]));return self; },
      order() {return self;},
      limit(value) {max=value;return self;},
      maybeSingle() { const result=read();return Promise.resolve({...result,data:result.data?.[0]??null}); },
      then(resolve) {resolve(read());},
    };
    function read() {
      let rows=[];
      if(table==="schoolnet_school_memberships") {
        if(fields!=="school_id" && (fields!=="id" || !head)) throw Error("Membership projection");
        rows=mode==="empty"?[]:[
          {id:"mA",school_id:"A",user_id:"user-A",member_role:"school_admin",status:"active",revoked_at:null},
          {id:"mB",school_id:"B",user_id:"user-B",member_role:"school_admin",status:"active",revoked_at:null},
          {id:"teacher",school_id:"B",user_id:"user-A",member_role:"teacher",status:"active",revoked_at:null},
        ];
      } else if(table==="schoolnet_schools") {
        if(fields!=="id,code,name,contact_email,status") throw Error("School projection");
        rows=[school,foreign];
      } else if(table==="schoolnet_school_audit") {
        if(fields!=="action,created_at" || max!==20) throw Error("Audit projection");
        if(mode==="audit-error") return {data:null,error:{code:"42501"}};
        rows=[{id:"1",school_id:"A",action:"school_created",created_at:"2026-12-28T09:00:00Z"},{id:"2",school_id:"B",action:"=FOREIGN",created_at:"2026-12-28T10:00:00Z"}];
      } else throw Error("Unexpected table " + table);
      rows=rows.filter(row=>filters.every(fn=>fn(row))).slice(0,max);
      return {data:head?null:rows.map(row=>Object.fromEntries(fields.split(",").map(field=>[field,row[field]]))),error:null,count:rows.length};
    }
    return self;
  }
};
