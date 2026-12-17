const project="anttmbhaphkhmkoqsofd", role="lot5d_recovery_gateway";
export function connectionConfig(env){
 const url=new URL(env.LOT5D_RECOVERY_DATABASE_URL);
 const mode=env.LOT5D_RECOVERY_DB_MODE??"direct";
 const direct=mode==="direct"&&url.hostname==="db."+project+".supabase.co"&&url.username===role;
 // Exact host copied from Supabase Connect dialog; region is not enough.
 const session=mode==="session"&&env.LOT5D_RECOVERY_POOLER_HOST===url.hostname&&
 /^aws-\d+-eu-west-1\.pooler\.supabase\.com$/.test(url.hostname)&&url.username===role+"."+project;
 if((!direct&&!session)||url.protocol!=="postgresql:"||url.port!=="5432"||url.pathname!=="/postgres"||!url.password||url.search||url.hash||!env.LOT5D_RECOVERY_DB_CA_PEM||!env.LOT5D_RECOVERY_ANON_KEY)throw Error("Invalid gateway settings");
 return {host:url.hostname,port:5432,database:"postgres",user:url.username,password:decodeURIComponent(url.password),ssl:{ca:env.LOT5D_RECOVERY_DB_CA_PEM,rejectUnauthorized:true,servername:url.hostname},max:2,connectionTimeoutMillis:3000,idleTimeoutMillis:10000,statement_timeout:8000,query_timeout:10000,application_name:"schoolnet-lot5d-recovery"};
}
