import {type ProfessionalReadiness,professionalLabels} from "../lib/hostedProfessionalModel";
import {type PedagogicalCase} from "../lib/pedagogicalBulletinLabModel";
import {formatBulletinRank} from "../lib/hostedBulletinRankingModel";
import {formatDraftScore} from "../lib/pedagogicalBulletinDraftModel";
import {distinctionLabels,workSanctionLabels,attendanceSanctionLabels} from "../lib/hostedCouncilModel";
const display=(v:string|number|null)=>v??"—";
const duration=(n:number|null)=>n===null?"Indéterminé":Math.floor(n/60)+" h "+String(n%60).padStart(2,"0")+" min";
const date=(v:string|null)=>v?v.split("-").reverse().join("/"):"—";
export default function HostedProfessionalPanel({current,row,error,teacher,ack,onAck,onRefresh,busy}:{current:ProfessionalReadiness|null;row:PedagogicalCase;error:string;teacher:boolean;ack:boolean;onAck:(v:boolean)=>void;onRefresh?:()=>void;busy:boolean}){
 const f=current?.frozenDetails;
 return <section className="rounded-lg bg-white border border-indigo-200 p-4 space-y-3">
  <header className="flex flex-wrap justify-between gap-2"><div><h4 className="font-bold">Bulletin professionnel A4</h4><p className="text-xs text-slate-600">Constitution et contrôle des preuves · aucun accès famille.</p></div>{onRefresh&&<button type="button" className="sn-btn-ghost" onClick={onRefresh} disabled={busy}>Actualiser les preuves</button>}</header>
  {error?<p role="alert" className="text-sm text-red-700">{error}</p>:!current?<p role="status" className="text-sm">Contrôle des sources…</p>:<>
   <p className={current.state==="ready"?"text-sm font-semibold text-emerald-700":"text-sm font-semibold text-amber-800"}>{professionalLabels[current.state]}</p>
   {current.state==="council_pending"&&<p className="text-xs">La décision doit être confirmée après toute modification de l’identité, des présences ou des données pédagogiques.</p>}
   {current.state==="ready"&&current.attendanceState==="no_sessions"&&<p className="text-sm text-amber-800">Aucune séance exploitable : les absences et retards restent indéterminés. Spécimen pilote seulement, pas un bilan certifié.</p>}
   {teacher&&current.canSubmit&&current.attendanceState==="no_sessions"&&<label className="flex gap-2 items-start text-sm"><input type="checkbox" className="mt-1" checked={ack} disabled={busy} onChange={e=>onAck(e.target.checked)}/>Je confirme la constitution du spécimen avec assiduité indéterminée, sans inventer de zéro.</label>}
   {row.documentRevision===1&&row.state==="approved"&&<p className="text-xs text-slate-600">La révision historique reste conservée. Le responsable demande une correction avant la nouvelle soumission professionnelle.</p>}
   {f&&<>
    <div className="rounded border bg-slate-50 p-3 space-y-2 text-sm"><h5 className="font-semibold">Contenu figé — révision {row.documentRevision}</h5>
     <p className={current.digest===current.frozenDigest?"text-emerald-700":"text-red-700"}>{current.digest===current.frozenDigest?"Les sources actuelles correspondent à la révision.":"Sources modifiées ou incomplètes : renouveler la constitution."}</p>
     <p className="break-all text-xs font-mono">SHA-256 : {current.frozenDigest}</p>
     <dl className="grid grid-cols-1 sm:grid-cols-2 gap-2">{[
      ["Nom officiel",f.identity.officialName],["Matricule national",f.identity.nationalMatricule],["Inscription interne",f.identity.internalEnrollmentNumber],["Date de naissance",date(f.identity.birthDate)],["Lieu de naissance",f.identity.birthPlace],["Sexe",f.identity.schoolGender==="female"?"Féminin":f.identity.schoolGender==="male"?"Masculin":null],["Redoublant",f.identity.repeatingStatus==="yes"?"Oui":f.identity.repeatingStatus==="no"?"Non":null],["Photo scolaire",f.identity.photoState==="recorded"?"Enregistrée dans la version":"Non fournie"],["Fiche administrative",f.identity.recordVersion],["Établissement",f.identity.schoolName],["Classe",f.identity.className],["Année scolaire",f.identity.schoolYearName],["Période",f.identity.periodName],["Professeur principal",f.principalName],["Effectif",f.ranking.studentCount],["Rang général",formatBulletinRank(f.ranking.rank,f.ranking.tied)],["Moyenne de classe",formatDraftScore(f.ranking.classAverage)],["Moyenne maximale",formatDraftScore(f.ranking.classMax)],["Moyenne minimale",formatDraftScore(f.ranking.classMin)]
     ].map(([key,val])=><div key={String(key)}><dt className="text-xs text-slate-600">{key}</dt><dd className="font-medium break-words">{display(val)}</dd></div>)}</dl>
     <div className="overflow-x-auto"><table className="w-full min-w-[430px] text-left"><thead><tr><th>Matière</th><th>Rang</th><th>Enseignant et visa figés</th></tr></thead><tbody>{row.snapshot.subjects.map(s=>{const rank=f.ranking.subjects.find(r=>r.subjectId===s.subjectId)!,visa=f.subjectVisas.find(v=>v.subjectId===s.subjectId)!;return <tr key={s.subjectId} className="border-t"><th className="py-2 pr-2">{s.subjectName}</th><td className="pr-2">{formatBulletinRank(rank.rank,rank.tied)}</td><td className="break-words">{visa.teacherName}<br/><span className="text-xs">{new Date(visa.visaAt).toLocaleString("fr-FR")}</span></td></tr>;})}</tbody></table></div>
     <h5 className="font-semibold">Assiduité figée</h5><p>Absences justifiées : {duration(f.attendance.justifiedMinutes)} · non justifiées : {duration(f.attendance.unjustifiedMinutes)} · retards : {display(f.attendance.late)} / {duration(f.attendance.lateMinutes)}.</p><p className="text-xs">Couverture de la période non certifiée.</p>
     <h5 className="font-semibold">Conseil de classe confirmé</h5><p>{date(f.council.decision.councilDate)} · {f.council.decision.reference}</p><p className="whitespace-pre-wrap break-words">{f.council.decision.appreciation}</p><p>{distinctionLabels[f.council.decision.distinction]} · {workSanctionLabels[f.council.decision.workSanction]} · {attendanceSanctionLabels[f.council.decision.attendanceSanction]}</p>
    </div>
   </>}
  </>}
 </section>;
}
