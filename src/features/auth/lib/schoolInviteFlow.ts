import type { SupabaseClient, Session } from "@supabase/supabase-js";
import type { SchoolInvite } from "./schoolInviteModel.ts";
function mismatch(): never { throw Object.assign(new Error("Invitation non vérifiée"),{code:"INVITATION_MISMATCH"}); }
// Only called with a dedicated, non-persisting client. The real authority is the
// OTP redeemed by GoTrue, followed by getUser with the exact resulting token.
// Profile role is checked through the normal RLS-scoped client.
export function createSchoolInviteFlow(client: SupabaseClient, invitation: SchoolInvite) {
  let link: SchoolInvite | null=invitation;
  let target: string|null=null;
  let busy=false,closed=false;
  async function checkedSession(expected: string): Promise<Session> {
    const {data,error}=await client.auth.getSession();
    const session=data.session;
    if(error||!session||session.user.id!==expected||session.expires_at===undefined||session.expires_at<=Math.floor(Date.now()/1000))mismatch();
    const verified=await client.auth.getUser(session.access_token);
    if(verified.error||verified.data.user?.id!==expected)mismatch();
    const profile=await client.from("profiles").select("id,role").eq("id",expected).maybeSingle();
    if(profile.error||profile.data?.id!==expected||profile.data.role!=="school_admin")mismatch();
    const latest=await client.auth.getSession();
    if(latest.error||latest.data.session?.access_token!==session.access_token||latest.data.session.user.id!==expected)mismatch();
    return session;
  }
  async function clear(){
    target=null;link=null;closed=true;
    // Never sign out other sessions. An isolated client owns only this session.
    try{await client.auth.signOut({scope:"local"});}catch{/* no persistent session */}
  }
  return {
    async verify(){
      if(busy||closed||!link)mismatch();
      busy=true;const current=link;link=null;
      try{
        const {data,error}=await client.auth.verifyOtp({token_hash:current.token,type:current.kind});
        if(error)throw error;
        if(!data.session||data.user?.id!==current.target||data.session.user.id!==current.target)mismatch();
        const session=await checkedSession(current.target);
        if(closed||session.access_token!==data.session.access_token)mismatch();
        target=current.target;
        return {email:session.user.email??""};
      }catch(e){await clear();throw e;}finally{busy=false;}
    },
    async changePassword(password:string){
      if(busy||closed||!target)mismatch();
      if(password.length<12)throw Object.assign(new Error("Password length"),{code:"weak_password"});
      busy=true;
      try{
        const expected=target;
        await checkedSession(expected);
        if(closed||target!==expected)mismatch();
        const {data,error}=await client.auth.updateUser({password});
        if(error)throw error;
        if(data.user?.id!==expected)mismatch();
        await clear();
      }catch(e){
        // Reuse the same verified isolated session only for an explicitly
        // rejected password. Never silently replay an ambiguous network write.
        const code=typeof e==="object"&&e!==null&&"code" in e?e.code:"";
        if(code!=="same_password"&&code!=="weak_password")await clear();
        throw e;
      }finally{busy=false;}
    },
    close:clear,
  };
}
