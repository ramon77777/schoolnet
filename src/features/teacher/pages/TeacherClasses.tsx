import { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { useAuth } from "@/lib/auth/AuthProvider";
import {
  getTeacherAttendanceClasses,
  getTeacherClassOverview,
  getAttendanceErrorMessage,
} from "@/features/attendance/lib/attendanceApi";
import type { AttendanceCourse, AttendanceStudent, TeacherAttendanceClass } from "@/features/attendance/types/attendance.types";

// The teacher can consult only the same roster used by official attendance.
// New classes and student assignments are administrative operations.
export default function TeacherClasses() {
  const { user, loading } = useAuth();
  if (loading) return <p role="status" className="sn-card p-5">Vérification de la session…</p>;
  if (!user?.id || user.isDemo || user.role !== "teacher") {
    return <p role="alert" className="sn-card p-5">Accès enseignant réel requis.</p>;
  }
  return <ClassWorkspace key={user.id} teacherId={user.id} />;
}

function ClassWorkspace({ teacherId }: { teacherId: string }) {
  const [classes, setClasses] = useState<TeacherAttendanceClass[] | null>(null);
  const [selectedId, setSelectedId] = useState("");
  const [revision, setRevision] = useState(0);
  const [error, setError] = useState("");

  useEffect(() => {
    let active = true;
    void getTeacherAttendanceClasses(teacherId).then(rows => {
      if (!active) return;
      setClasses(rows);
      setSelectedId(current => rows.some(row => row.id === current) ? current : rows[0]?.id ?? "");
    }).catch(cause => {
      if (active) {
        setClasses([]);
        setError(getAttendanceErrorMessage(cause, "Impossible de charger vos classes."));
      }
    });
    return () => { active = false; };
  }, [teacherId, revision]);

  function refresh() {
    setClasses(null);
    setError("");
    setRevision(value => value + 1);
  }

  const selected = classes?.find(item => item.id === selectedId);
  return <main className="space-y-5 pb-10">
    <header className="sn-card flex flex-wrap items-start justify-between gap-4 p-5 md:p-7">
      <div>
        <h1 className="text-2xl font-extrabold text-slate-950">Mes classes</h1>
        <p className="mt-2 text-sm text-slate-600">Consultez les classes, les élèves et les cours qui vous sont affectés. Les affectations sont gérées par l'administration.</p>
      </div>
      <button type="button" className="sn-btn-ghost" disabled={classes === null} onClick={refresh}>Actualiser</button>
    </header>
    {error ? <p role="alert" className="sn-card p-5 text-red-700">{error}</p>
      : classes === null ? <p role="status" className="sn-card p-5">Chargement des classes…</p>
      : classes.length === 0 ? <p className="sn-card p-5">Aucune classe ne vous est actuellement affectée.</p>
      : <div className="grid items-start gap-4 lg:grid-cols-3">
        <section aria-label="Classes affectées" className="sn-card space-y-2 p-3">
          {classes.map(item => <button key={item.id} type="button" aria-pressed={item.id === selectedId}
            className={`w-full rounded-xl p-4 text-left transition ${item.id === selectedId ? "bg-blue-600 text-white" : "bg-slate-50 text-slate-900 hover:bg-slate-100"}`}
            onClick={() => setSelectedId(item.id)}>
            <span className="block font-semibold">{item.name}</span>
            <span className="block text-sm">{[item.schoolName, item.schoolYear].filter(Boolean).join(" · ") || "Année non renseignée"}</span>
            <span className="mt-1 block text-xs">{item.learningContext === "school" ? "Classe officielle" : item.learningContext === "free_group" ? "SCHOOLNET Général · Classe libre" : "Classe complémentaire"}</span>
          </button>)}
        </section>
        {selected && <ClassDetails key={selected.id + "|" + revision} teacherId={teacherId} item={selected} />}
      </div>}
    <nav className="flex flex-wrap gap-2" aria-label="Actions pédagogiques">
      <Link className="sn-btn-primary" to="/app/teacher/attendance">Présences et absences</Link>
      <Link className="sn-btn-ghost" to="/app/teacher/courses">Mes cours</Link>
      <Link className="sn-btn-ghost" to="/app/teacher/assessments">Évaluations</Link>
    </nav>
  </main>;
}

function ClassDetails({ teacherId, item }: { teacherId: string; item: TeacherAttendanceClass }) {
  const [details, setDetails] = useState<{ students: AttendanceStudent[]; courses: AttendanceCourse[] } | null>(null);
  const [error, setError] = useState("");
  useEffect(() => {
    let active = true;
    void getTeacherClassOverview(teacherId, item).then(result => {
      if (active) setDetails(result);
    }).catch(cause => {
      if (active) setError(getAttendanceErrorMessage(cause, "Impossible de consulter cette classe."));
    });
    return () => { active = false; };
  }, [teacherId, item]);
  return <section className="space-y-4 lg:col-span-2" aria-label="Détails de la classe">
    <div className="sn-card p-5">
      <h2 className="text-xl font-bold">{item.name}</h2>
      <p className="text-sm text-slate-600">{[item.schoolName, item.schoolYear].filter(Boolean).join(" · ")}</p>
    </div>
    {error ? <p role="alert" className="sn-card p-5 text-red-700">{error}</p>
      : !details ? <p role="status" className="sn-card p-5">Chargement des élèves et des cours…</p>
      : <>
        <section className="sn-card p-5">
          <h3 className="font-semibold">Élèves de la classe ({details.students.length})</h3>
          {details.students.length === 0 ? <p className="mt-3 text-sm text-slate-600">Aucun élève accessible pour cette classe.</p>
            : <ul className="mt-3 divide-y divide-slate-100">{details.students.map(student => <li key={student.id} className="py-3 text-sm font-medium">{student.fullName}</li>)}</ul>}
        </section>
        <section className="sn-card p-5">
          <h3 className="font-semibold">Cours associés ({details.courses.length})</h3>
          {details.courses.length === 0 ? <p className="mt-3 text-sm text-slate-600">Aucun cours associé à votre compte pour cette classe.</p>
            : <ul className="mt-3 divide-y divide-slate-100">{details.courses.map(course => <li key={course.id} className="flex justify-between gap-3 py-3 text-sm"><span>{course.title}</span><span className="text-slate-600">{course.status === "active" ? "Actif" : "Archivé"}</span></li>)}</ul>}
        </section>
      </>}
  </section>;
}
