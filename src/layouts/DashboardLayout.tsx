import { DOCUMENTS_RELEASED } from "@/features/school-documents/lib/documentsRelease";
// src/layouts/DashboardLayout.tsx
import {
  Link,
  NavLink,
  Outlet,
  useLocation,
  useNavigate,
} from "react-router-dom";
import {
  useCallback,
  useEffect,
  useMemo,
  useState,
} from "react";
import {
  usePlatformBranding,
} from "@/lib/platform/usePlatformBranding";
import { useAuth, type UserRole } from "@/lib/auth/AuthProvider";
import { supabase } from "@/lib/supabaseClient";
import { clearAuthUser, getDefaultPathByRole } from "@/lib/auth";
import { completeLogout } from "@/lib/auth/completeLogout";
import NotificationBell from "@/features/notifications/components/NotificationBell";
import {canOpenPublicationPilot} from "@/features/official-documents/lib/hostedPublicationApi";
import {operationalR25Enabled} from "@/features/official-documents/lib/r25OperationalApi";
import {canOpenR25Ui} from "@/features/official-documents/lib/r25PublicationUiApi";
import usePendingPublicRequestsCount from "@/features/enrollments/hooks/usePendingPublicRequestsCount";
import { useMessagingNotifications } from "@/features/messaging/hooks/useMessagingNotifications";
import schoolnetLogo from "@/assets/branding/schoolnet-logo.png";
import { createPortal } from "react-dom";
import { SCHOOL_LIFE_RELEASED } from "@/features/school-life/lib/schoolLifeRelease";
import { REAL_FINANCE_AVAILABLE, TEST_FINANCE_UI_AVAILABLE, realFinancePaths } from "@/features/school-finance/lib/financeMode";
import { TARIFFS_RELEASED } from "@/features/school-finance/lib/tariffsRelease";
import { tariffContext } from "@/features/school-finance/api/tariffsApi";
import { CLAIMS_RELEASED } from "@/features/school-finance/lib/claimsRelease";
import { FINANCIAL_CONTROL_RELEASED } from "@/features/school-finance/lib/financialControlRelease";
import { PAYMENTS_RELEASED } from "@/features/school-finance/lib/paymentsRelease";
import { FOLLOWUP_RELEASED } from "@/features/school-life/lib/followupRelease";
import { FAMILY_INFORMATION_RELEASED } from "@/features/school-life/lib/familyInformationRelease";
import { INCIDENTS_RELEASED } from "@/features/school-life/lib/incidentsRelease";
import { SCHOOL_TIMETABLE_RELEASED } from "@/features/timetable/lib/schoolTimetableRelease";

const navItem = ({ isActive }: { isActive: boolean }) =>
  `sn-nav-item ${isActive ? "sn-nav-item-active" : "sn-nav-item-inactive"}`;

function roleLabel(role: UserRole) {
  if (role === "admin") return "Super Administrateur";
  if (role === "school_admin") return "Administrateur d’établissement";
  if (role === "teacher") return "Enseignant";
  if (role === "parent") return "Parent / Tuteur";
  return "Apprenant";
}

function roleInitial(role: UserRole) {
  if (role === "admin") return "SA";
  if (role === "school_admin") return "AE";
  if (role === "teacher") return "E";
  if (role === "parent") return "P";
  return "A";
}

function messagingPath(role: UserRole) {
  if (role === "admin") return "/app/admin/messages";
  if (role === "school_admin") return "/app/school/messages";
  if (role === "teacher") return "/app/teacher/messages";
  if (role === "parent") return "/app/parent/messages";
  return "/app/student/messages";
}

function UnreadMessagesBadge({
  count,
}: {
  count: number;
}) {
  if (count <= 0) return null;

  return (
    <span
      className="
        flex min-w-5 h-5 items-center justify-center
        rounded-full bg-red-500 px-1.5
        text-[10px] font-bold text-white
        shadow-sm
      "
      aria-label={`${count} message${count > 1 ? "s" : ""} non lu${count > 1 ? "s" : ""}`}
    >
      {count > 99 ? "99+" : count}
    </span>
  );
}


function spaceLabel(role: UserRole) {
  if (role === "admin") return "🛠️ Super Administration";
  if (role === "school_admin") return "🏫 Espace Établissement";
  if (role === "teacher") return "👩‍🏫 Espace Enseignant";
  if (role === "parent") return "👨‍👩‍👧 Espace Parent / Tuteur";
  return "🎓 Espace Apprenant";
}

function subtitle(
  role: UserRole,
  platformName: string
) {
  if (role === "school_admin") {
    return "Espace limité à votre établissement";
  }
  if (role === "admin") {
    return "Gestion de la plateforme et des utilisateurs";
  }

  if (role === "teacher") {
    return "Gestion de vos classes et évaluations";
  }

  if (role === "parent") {
    return "Suivi et informations pour vos enfants";
  }

  return `Ravi de te revoir sur ${platformName}`;
}

function isPathAllowedForRole(pathname: string, role: UserRole) {
  if (pathname === "/app/profile" || pathname === "/app/notifications" || pathname === "/app/guides") return true;
  if (role === "admin") return pathname.startsWith("/app/admin");
  if (role === "school_admin") return pathname.startsWith("/app/school");
  if (role === "teacher") return pathname.startsWith("/app/teacher");
  if (role === "parent") return pathname.startsWith("/app/parent");
  return pathname.startsWith("/app/student");
}

export default function DashboardLayout() {
  const { user, loading, clearDemo } = useAuth();
  const { pathname } = useLocation();
  const navigate = useNavigate();
  const { branding } = usePlatformBranding();
  const {
    unreadCount,
    incomingAlert,
    dismissIncomingAlert,
    requestBrowserNotificationPermission,
  } = useMessagingNotifications();
  const pendingPublicRequests = usePendingPublicRequestsCount();

  const [failedLogoUrl, setFailedLogoUrl] =
    useState<string | null>(null);

  const [mobileMenuOpen, setMobileMenuOpen] =
    useState(false);
  const [loggingOut, setLoggingOut] = useState(false);
  const [logoutError, setLogoutError] = useState(false);

  // Sandbox-only financial menu after the scoped RPC confirms an available pilot.
  // A stale authorization is never reused for another identity; hidden tabs clear it.
  const [financeNavFor, setFinanceNavFor] = useState<string | null>(null);
  const financeActor = TEST_FINANCE_UI_AVAILABLE && TARIFFS_RELEASED && user && !user.isDemo && user.role === "school_admin" ? user.id : null;
  const financeNavigationAllowed = financeActor !== null && financeNavFor === financeActor;
  useEffect(() => {
    let generation = 0;
    setFinanceNavFor(null);
    if (!financeActor) return;
    const refresh = async () => {
      const g = ++generation;
      setFinanceNavFor(null);
      if (document.visibilityState === "hidden") return;
      try {
        const context = await tariffContext();
        if (g === generation && context.schools.length > 0) setFinanceNavFor(financeActor);
      } catch { /* fail closed */ }
    };
    void refresh();
    document.addEventListener("visibilitychange", refresh);
    window.addEventListener("focus", refresh);
    return () => {
      ++generation;
      document.removeEventListener("visibilitychange", refresh);
      window.removeEventListener("focus", refresh);
    };
  }, [financeActor]);


  const platformName = branding.platformName;
  const institutionName = branding.institutionName;
  const logoUrl = branding.logoUrl;

  const brandLogoError =
    Boolean(
      logoUrl &&
        failedLogoUrl === logoUrl
    );

  useEffect(() => {
    document.title = platformName;
  }, [platformName]);


  useEffect(() => {
    if (!mobileMenuOpen) return;

    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";

    return () => {
      document.body.style.overflow = previousOverflow;
    };
  }, [mobileMenuOpen]);

  // ✅ IMPORTANT: pas de Navigate en "render" qui change les hooks.
  useEffect(() => {
    if (loading) return;
    if (!user) {
      navigate("/auth/login", { replace: true });
      return;
    }
    if (!isPathAllowedForRole(pathname, user.role)) {
      navigate(getDefaultPathByRole(user.role), { replace: true });
    }
  }, [loading, user, pathname, navigate]);

  const displayName = user?.fullName ?? user?.email ?? "Utilisateur";
  const rLabel = user ? roleLabel(user.role) : "";
  const rInitial = user ? roleInitial(user.role) : "";
  const rSubtitle = user
    ? subtitle(user.role, platformName)
    : "";
  const rSpace = user ? spaceLabel(user.role) : "";
  const messagesUrl = user
    ? messagingPath(user.role)
    : "/app";

  const showIncomingMessageAlert =
    Boolean(incomingAlert) &&
    !pathname.includes("/messages");

  const canRequestBrowserNotifications =
    typeof window !== "undefined" &&
    "Notification" in window &&
    Notification.permission === "default";

  const onLogout = useCallback(async () => {
    if (loggingOut) return;
    setLoggingOut(true);
    setLogoutError(false);
    try {
      await completeLogout({
        isDemo: !!user?.isDemo,
        signOut: () => supabase.auth.signOut(),
        clearLocal: () => { clearAuthUser(); clearDemo(); },
        goToLogin: () => navigate("/auth/login", { replace: true }),
      });
    } catch {
      // Do not imply that logout succeeded when the SDK reported an error.
      setLogoutError(true);
    } finally {
      setLoggingOut(false);
    }
  }, [clearDemo, navigate, loggingOut, user?.isDemo]);

  const nav = useMemo(() => {
    if (!user) return null;

    return (
      <nav className="sn-card p-2 space-y-1">
        {user.role === "student" && (
          <>
            <div className="px-3 pt-2 pb-1 text-[11px] font-semibold text-gray-400 uppercase tracking-wider">
              Espace apprenant
            </div>

            <NavLink
              className={navItem}
              to="/app/student/dashboard"
            >
              📊 Tableau de bord
            </NavLink>

            <NavLink className={navItem} to="/app/student/enrollments">
              📁 Mon dossier scolaire
            </NavLink>
            {DOCUMENTS_RELEASED && !user.isDemo && <NavLink className={navItem} to="/app/student/documents">📄 Attestations de scolarité</NavLink>}

            <NavLink
              className={({ isActive }) =>
                navItem({
                  isActive: isActive || pathname.startsWith("/app/student/school-courses/"),
                })
              }
              to="/app/student/courses"
            >
              📘 Mes cours
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/student/live"
            >
              &#127909; Cours en direct
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/student/quiz"
            >
              🧪 Quiz
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/student/homework"
            >
              📫 Devoirs
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/student/exams"
            >
              📝 Examens
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/student/averages"
            >
              📊 Moyennes
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/student/report-cards"
            >
              📄 Mes bulletins
            </NavLink>
            {!operationalR25Enabled()&&canOpenPublicationPilot(user,"student")&&<NavLink className={navItem} to="/app/student/published-bulletins">📄 Bulletins publiés (test)</NavLink>}
            {!operationalR25Enabled()&&canOpenR25Ui(user,"student")&&<NavLink className={navItem} to="/app/student/r25-bulletins">📄 Bulletins R2.5 (test)</NavLink>}

            <NavLink
              className={navItem}
              to="/app/student/progress"
            >
              📈 Progression
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/student/attendance"
            >
              🕒 Présences & absences
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/student/timetable"
            >
              📅 Emploi du temps
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/student/messages"
            >
              <span className="flex w-full items-center justify-between gap-3">
                <span>💬 Messagerie</span>
                <UnreadMessagesBadge count={unreadCount} />
              </span>
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/student/class-feed"
            >
              🏫 Espace de classe
            </NavLink>
          </>
        )}

        {user.role === "parent" && (
          <>
            <div className="px-3 pt-2 pb-1 text-[11px] font-semibold text-gray-400 uppercase tracking-wider">
              Espace parent
            </div>

            <NavLink
              className={navItem}
              to="/app/parent/dashboard"
            >
              📊 Tableau de bord
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/parent/children"
            >
              👧 Mes enfants
            </NavLink>

            <NavLink className={navItem} to="/app/parent/enrollments">
              📁 Dossiers scolaires
            </NavLink>
            {DOCUMENTS_RELEASED && !user.isDemo && <NavLink className={navItem} to="/app/parent/documents">📄 Attestations de scolarité</NavLink>}

            <NavLink
              className={navItem}
              to="/app/parent/live"
            >
              &#127909; Cours en direct
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/parent/deadlines"
            >
              🗓️ Échéances
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/parent/results"
            >
              📈 Résultats
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/parent/averages"
            >
              📊 Moyennes
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/parent/report-cards"
            >
              📄 Bulletins
            </NavLink>
            {!operationalR25Enabled()&&canOpenPublicationPilot(user,"parent")&&<NavLink className={navItem} to="/app/parent/published-bulletins">📄 Bulletins publiés (test)</NavLink>}
            {!operationalR25Enabled()&&canOpenR25Ui(user,"parent")&&<NavLink className={navItem} to="/app/parent/r25-bulletins">📄 Bulletins R2.5 (test)</NavLink>}

            {FAMILY_INFORMATION_RELEASED && <NavLink className={navItem} to="/app/parent/school-information">🔔 Informations scolaires</NavLink>}
            <NavLink
              className={navItem}
              to="/app/parent/attendance"
            >
              🕒 Présences & absences
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/parent/timetable"
            >
              📅 Emploi du temps
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/parent/messages"
            >
              <span className="flex min-w-0 flex-1 items-center gap-2">
                <span>💬</span>

                <span>Messagerie</span>
              </span>

              {unreadCount > 0 && (
                <span
                  className="
                    ml-auto
                    flex h-5 min-w-5 shrink-0
                    items-center justify-center
                    rounded-full
                    bg-red-500 px-1.5
                    text-[10px] font-bold text-white
                    shadow-sm
                  "
                >
                  {unreadCount > 99 ? "99+" : unreadCount}
                </span>
              )}
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/parent/class-feed"
            >
              🏫 Espace de classe
            </NavLink>
          </>
        )}

        {user.role === "teacher" && (
          <>
            <div className="px-3 pt-2 pb-1 text-[11px] font-semibold text-gray-400 uppercase tracking-wider">
              Espace enseignant
            </div>

            <NavLink
              className={navItem}
              to="/app/teacher/dashboard"
            >
              📊 Tableau de bord
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/teacher/courses"
            >
              📚 Mes cours
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/teacher/live"
            >
              &#127909; Cours en direct
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/teacher/classes"
            >
              🏫 Mes classes
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/teacher/attendance"
            >
              ✅ Présences & absences
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/teacher/timetable"
            >
              📅 Emploi du temps
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/teacher/assessments"
            >
              🧪 Évaluations
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/teacher/grading"
            >
              ✅ Corrections
            </NavLink>

            <NavLink
              className={({isActive})=>navItem({
                isActive:isActive||pathname==="/app/teacher/official-averages",
              })}
              to="/app/teacher/averages"
            >
              📊 Moyennes
            </NavLink>

            <NavLink className={navItem} to="/app/teacher/coefficients">
              🧮 Mes coefficients
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/teacher/report-cards"
            >
              📝 Appréciations
            </NavLink>
            {canOpenR25Ui(user,"teacher")&&<NavLink className={navItem} to="/app/teacher/r25-pedagogical">📋 Préparation des bulletins R2.5 (test)</NavLink>}

            <NavLink
              className={navItem}
              to="/app/teacher/messages"
            >
              <span className="flex min-w-0 flex-1 items-center gap-2">
                <span>💬</span>
                <span>Messagerie</span>
              </span>

              {unreadCount > 0 && (
                <span
                  className="
                    ml-auto
                    flex h-5 min-w-5 shrink-0
                    items-center justify-center
                    rounded-full
                    bg-red-500 px-1.5
                    text-[10px] font-bold text-white
                    shadow-sm
                  "
                >
                  {unreadCount > 99
                    ? "99+"
                    : unreadCount}
                </span>
              )}
            </NavLink>

            <NavLink
              className={navItem}
              to="/app/teacher/class-feed"
            >
              🏫 Espace de classe
            </NavLink>
            {SCHOOL_LIFE_RELEASED && !user.isDemo && <NavLink className={navItem} to="/app/teacher/observations">📝 Observations et encouragements</NavLink>}
            {INCIDENTS_RELEASED && !user.isDemo && <NavLink className={navItem} to="/app/teacher/incidents">📋 Incidents scolaires</NavLink>}
          </>
        )}

        {user.role === "school_admin" && (
          <>
            <div className="px-3 pt-2 pb-1 text-[11px] font-semibold text-gray-400 uppercase tracking-wider">
              Administration de l’établissement
            </div>
            <NavLink className={navItem} to="/app/school/dashboard">🏫 Mon établissement</NavLink>
            {DOCUMENTS_RELEASED && !user.isDemo && <NavLink className={navItem} to="/app/school/documents">📄 Attestations de scolarité</NavLink>}
            <NavLink className={navItem} to="/app/school/messages">💬 Messagerie scolaire{unreadCount > 0 ? ` (${unreadCount})` : ""}</NavLink>
            <NavLink className={navItem} to="/app/school/class-feed">📰 Fil de classe</NavLink>
            {SCHOOL_LIFE_RELEASED && !user.isDemo && <NavLink className={navItem} to="/app/school/observations">📝 Observations et encouragements</NavLink>}
            {INCIDENTS_RELEASED && !user.isDemo && <NavLink className={navItem} to="/app/school/incidents">📋 Incidents scolaires</NavLink>}
            {FOLLOWUP_RELEASED && !user.isDemo && <NavLink className={navItem} to="/app/school/life-followup">📊 Suivi de la vie scolaire</NavLink>}
            {FOLLOWUP_RELEASED && !user.isDemo && <NavLink className={navItem} to="/app/school/disciplinary-policy">📋 Règlement intérieur</NavLink>}
            {REAL_FINANCE_AVAILABLE && !user.isDemo && <NavLink className={({isActive}) => navItem({isActive: isActive || pathname.startsWith("/app/school/finance-real/")})} to={realFinancePaths.tariffs}>💳 Finances</NavLink>}
            {TARIFFS_RELEASED && !user.isDemo && financeNavigationAllowed && <NavLink className={navItem} to="/app/school/fee-tariffs">💳 Barèmes scolaires (TEST)</NavLink>}
            {CLAIMS_RELEASED && !user.isDemo && financeNavigationAllowed && <NavLink className={navItem} to="/app/school/fee-claims">💳 Créances et échéanciers (TEST)</NavLink>}
            {PAYMENTS_RELEASED && !user.isDemo && financeNavigationAllowed && <NavLink className={navItem} to="/app/school/fee-payments">💳 Encaissements (TEST)</NavLink>}
            {FINANCIAL_CONTROL_RELEASED && !user.isDemo && financeNavigationAllowed && <NavLink className={navItem} to="/app/school/financial-control">📊 Suivi financier (TEST)</NavLink>}
            <NavLink className={navItem} to="/app/school/classes">🏫 Classes</NavLink>
            <NavLink className={navItem} to="/app/school/teachers">👩‍🏫 Enseignants</NavLink>
            <NavLink className={navItem} to="/app/school/students">🎓 Élèves</NavLink>
            <NavLink className={navItem} to="/app/school/assignments">📚 Affectations</NavLink>
            <NavLink className={navItem} to="/app/school/pedagogy">📊 Pilotage pédagogique</NavLink>
            <NavLink className={navItem} to="/app/school/attendance">📋 Présences officielles</NavLink>
            <NavLink className={navItem} to="/app/school/report-readiness">📄 {operationalR25Enabled() ? "Bulletins" : "Préparation des bulletins"}</NavLink>
            {!operationalR25Enabled()&&canOpenPublicationPilot(user,"school_admin")&&<NavLink className={navItem} to="/app/school/bulletin-publication">📄 Publication des bulletins</NavLink>}
            {!operationalR25Enabled()&&<NavLink className={navItem} to="/app/school/report-specimen">📝 Maquette de bulletin</NavLink>}
            <NavLink className={navItem} to="/app/school/courses">📘 Cours officiels</NavLink>
            {SCHOOL_TIMETABLE_RELEASED && <><NavLink className={navItem} to="/app/school/rooms">🚪 Salles</NavLink><NavLink className={navItem} to="/app/school/timetable">📅 Emplois du temps</NavLink></>}
             <NavLink className={navItem} to="/app/school/assessments">🧪 Évaluations officielles</NavLink>
            <NavLink className={navItem} to="/app/school/academic-subjects">📚 Matières de mon établissement</NavLink>
            <NavLink className={navItem} to="/app/school/grading-settings">📐 Périodes et coefficients</NavLink>
            {!operationalR25Enabled()&&canOpenR25Ui(user,"school_admin")&&<NavLink className={navItem} to="/app/school/r25-publication-settings">⚙️ Mode de publication</NavLink>}
            {!operationalR25Enabled()&&canOpenR25Ui(user,"school_admin")&&<NavLink className={navItem} to="/app/school/r25-publication">📄 Publication R2.5 (test)</NavLink>}
            {!operationalR25Enabled()&&canOpenR25Ui(user,"school_admin")&&<NavLink className={navItem} to="/app/school/r25-pedagogical">📋 Approbation pédagogique R2.5 (test)</NavLink>}
             <NavLink className={navItem} to="/app/school/official-general-averages">📊 Moyennes générales</NavLink>
          </>
        )}

        {user.role === "admin" && (
          <>
            <div className="px-3 pt-2 pb-1 text-[11px] font-semibold text-gray-400 uppercase tracking-wider">
              Administration
            </div>
            <NavLink className={navItem} to="/app/admin/dashboard">📊 Tableau de bord</NavLink>
            <NavLink className={navItem} to="/app/admin/users">👥 Utilisateurs</NavLink>
            <NavLink className={navItem} to="/app/admin/schools">🏫 Établissements</NavLink>
            {canOpenR25Ui(user,"admin")&&<NavLink className={navItem} to="/app/admin/r25-publication-settings">⚙️ Publication des bulletins</NavLink>}
            {canOpenR25Ui(user,"admin")&&<NavLink className={navItem} to="/app/admin/r25-publication-access">🔐 Habilitations des bulletins (test)</NavLink>}
            <NavLink className={navItem} to="/app/admin/school-invitations">✉ Invitations des écoles</NavLink>
            <NavLink className={navItem} to="/app/admin/classes">🏫 Classes</NavLink>
            <NavLink className={navItem} to="/app/admin/subscriptions">💳 Offres et abonnements</NavLink>
            <NavLink className={navItem} to="/app/admin/live" > 🎥 Cours en direct</NavLink>
            <NavLink className={navItem} to="/app/admin/enrollment-requests">
              <span className="flex w-full items-center justify-between gap-3">
                <span>&#128233; Demandes publiques</span>
                {pendingPublicRequests > 0 && (
                  <span
                    aria-label={"Demandes nouvelles : " + pendingPublicRequests}
                    className="flex h-5 min-w-5 shrink-0 items-center justify-center rounded-full bg-red-500 px-1.5 text-[10px] font-bold text-white"
                  >
                    {pendingPublicRequests > 99 ? "99+" : pendingPublicRequests}
                  </span>
                )}
              </span>
            </NavLink>
            <NavLink className={navItem} to="/app/admin/enrollments"> 📝 Inscriptions</NavLink>
            <NavLink className={navItem} to="/app/admin/year-rollover">📆 Passage d’année</NavLink>
            <NavLink className={navItem} to="/app/admin/attendance" > 📋 Présences & absences </NavLink>
            <NavLink className={navItem} to="/app/admin/timetable" > 📅 Emploi du temps </NavLink>
            <NavLink className={navItem} to="/app/admin/rooms">🚪 Salles de classe</NavLink>
            <NavLink className={navItem} to="/app/admin/school-years">📅 Années scolaires</NavLink>
            <NavLink className={navItem} to="/app/admin/averages"> 🧮 Moyennes</NavLink>
            <NavLink className={navItem} to="/app/admin/report-cards" >📄 Bulletins </NavLink>
            <NavLink
              className={navItem}
              to="/app/admin/messages"
            >
              <span className="flex w-full items-center justify-between gap-3">
                <span>💬 Messagerie</span>
                <UnreadMessagesBadge count={unreadCount} />
              </span>
            </NavLink>
            <NavLink
              className={navItem}
              to="/app/admin/class-feed"
            >
              🏫 Espace de classe
            </NavLink>
            <NavLink className={navItem} to="/app/admin/content">📚 Contenu</NavLink>
            <NavLink className={navItem} to="/app/admin/public-site">🌐 Site public</NavLink>
            <NavLink className={navItem} to="/app/admin/settings">⚙️ Paramètres</NavLink>
          </>
        )}

        <NavLink className={navItem} to="/app/guides">
          📖 Guides d’utilisation
        </NavLink>

        <NavLink className={navItem} to="/app/profile">
          👤 Mon profil
        </NavLink>

        <div className="h-px bg-gray-100 my-2" />

        <button
          type="button"
          onClick={onLogout}
          disabled={loggingOut}
          className="
            group
            w-full
            flex items-center justify-between gap-3
            rounded-2xl
            border border-gray-100
            bg-white
            px-3 py-2.5
            text-left
            shadow-sm
            transition-all duration-200
            hover:-translate-y-0.5
            hover:border-red-100
            hover:bg-red-50
            hover:shadow-md
            active:translate-y-0
          "
        >
          <div className="flex min-w-0 items-center gap-3">
            <div
              className="
                flex h-9 w-9 shrink-0
                items-center justify-center
                rounded-xl
                bg-gray-50
                text-gray-500
                transition-all duration-200
                group-hover:bg-red-100
                group-hover:text-red-600
              "
            >
              <svg
                xmlns="http://www.w3.org/2000/svg"
                viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                strokeWidth="2"
                strokeLinecap="round"
                strokeLinejoin="round"
                className="h-4.5 w-4.5"
                aria-hidden="true"
              >
                <path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4" />
                <polyline points="16 17 21 12 16 7" />
                <line x1="21" y1="12" x2="9" y2="12" />
              </svg>
            </div>

            <div className="min-w-0">
              <div
                className="
                  text-sm font-semibold text-gray-700
                  transition-colors duration-200
                  group-hover:text-red-700
                "
              >
                {loggingOut ? "Déconnexion en cours…" : "Déconnexion"}
              </div>

              <div
                className="
                  truncate text-[11px] text-gray-400
                  transition-colors duration-200
                  group-hover:text-red-500
                "
              >
                Quitter votre espace
              </div>
            </div>
          </div>

          <div
            className="
              flex h-7 w-7 shrink-0
              items-center justify-center
              rounded-full
              text-sm text-gray-400
              transition-all duration-200
              group-hover:translate-x-0.5
              group-hover:bg-red-100
              group-hover:text-red-600
            "
          >
            →
          </div>
        </button>
        {logoutError && <p role="alert" className="px-3 py-2 text-xs font-medium text-red-700">La déconnexion n’a pas abouti. Réessayez avant de quitter votre appareil.</p>}
      </nav>
    );
  }, [user, onLogout, unreadCount, pendingPublicRequests, pathname, financeNavigationAllowed, loggingOut, logoutError]);

  // ✅ Loading UI (évite les redirections pendant loading)
  if (loading) {
    return (
      <div className="min-h-screen flex items-center justify-center">
        <div className="sn-card p-6 text-sm text-gray-600">Chargement…</div>
      </div>
    );
  }

  // ✅ Si pas d'user, l'useEffect va naviguer. On évite de rendre un layout cassé.
  if (!user) return null;

  return (
    <div className="min-h-screen overflow-x-hidden sn-soft-bg">
      {mobileMenuOpen && (
        <div className="fixed inset-0 z-[100] lg:hidden">
          {/* Fond sombre */}
          <button
            type="button"
            aria-label="Fermer le menu"
            className="absolute inset-0 bg-slate-950/50 backdrop-blur-[2px]"
            onClick={() => setMobileMenuOpen(false)}
          />

          {/* Drawer */}
          <aside
            className="
              absolute inset-y-0 left-0
              w-[min(88vw,320px)]
              overflow-y-auto
              bg-slate-50
              p-4
              shadow-2xl
            "
          >
            <div className="mb-4 flex items-center justify-between gap-3">
              <Link
                to="/"
                title="Retour au site public"
                onClick={() => setMobileMenuOpen(false)}
                className="
                  flex h-14 w-14 shrink-0
                  items-center justify-center
                  overflow-hidden rounded-2xl
                  border border-gray-100
                  bg-white p-1.5 shadow-sm
                "
              >
                <img
                  src={
                    logoUrl && !brandLogoError
                      ? logoUrl
                      : schoolnetLogo
                  }
                  alt={`Logo ${platformName}`}
                  className="h-full w-full object-contain"
                  onError={() => {
                    if (logoUrl) {
                      setFailedLogoUrl(logoUrl);
                    }
                  }}
                  onLoad={() => {
                    if (logoUrl) {
                      setFailedLogoUrl(null);
                    }
                  }}
                />
              </Link>

              <button
                type="button"
                onClick={() => setMobileMenuOpen(false)}
                className="
                  flex h-10 w-10
                  items-center justify-center
                  rounded-xl
                  border border-slate-200
                  bg-white
                  text-xl font-bold text-slate-500
                  shadow-sm
                  transition
                  hover:bg-slate-100
                  hover:text-slate-900
                "
                aria-label="Fermer le menu"
              >
                ×
              </button>
            </div>

            <div className="mb-4 rounded-2xl border border-slate-200 bg-white p-4 shadow-sm">
              <div className="flex items-center gap-3">
                <div
                  className="
                    flex h-10 min-w-10
                    items-center justify-center
                    rounded-full
                    bg-blue-600 px-3
                    font-semibold text-white
                  "
                >
                  {rInitial}
                </div>

                <div className="min-w-0">
                  <div className="truncate text-sm font-bold text-slate-900">
                    {displayName}
                  </div>

                  <div className="text-xs text-slate-500">
                    {rLabel}
                  </div>
                </div>
              </div>
            </div>

            <div
              onClick={(event) => {
                const target = event.target as HTMLElement;

                if (target.closest("a")) {
                  setMobileMenuOpen(false);
                }
              }}
            >
              {nav}
            </div>

            <div className="mt-4 px-2 text-xs leading-5 text-gray-500">
              Astuce : les accès sont protégés par rôle. Si tu tapes
              une URL d’un autre rôle, tu seras redirigé
              automatiquement.
            </div>
          </aside>
        </div>
      )}
      <div className="min-h-screen lg:flex">
        <aside className="hidden w-72 shrink-0 space-y-4 p-4 lg:block">
          <div className="sn-card p-4">
            <div className="flex items-start justify-between gap-3">
              <Link
                to="/"
                title="Retour au site public"
                className="flex h-14 w-14 shrink-0 items-center justify-center overflow-hidden rounded-2xl border border-gray-100 bg-white p-1.5 shadow-sm transition hover:shadow-md"
              >
                <img
                  src={
                    logoUrl && !brandLogoError
                      ? logoUrl
                      : schoolnetLogo
                  }
                  alt={`Logo ${platformName}`}
                  className="h-full w-full object-contain"
                  onError={() => {
                    if (logoUrl) {
                      setFailedLogoUrl(logoUrl);
                    }
                  }}
                  onLoad={() => {
                    if (logoUrl) {
                      setFailedLogoUrl(null);
                    }
                  }}
                />
              </Link>

              <div className="flex h-10 min-w-10 shrink-0 items-center justify-center rounded-full bg-blue-600 px-3 font-semibold text-white shadow-sm">
                {rInitial}
              </div>
            </div>

            <div className="mt-3 text-xs text-gray-500">
              Connecté :{" "}
              <span className="font-semibold text-gray-700">
                {displayName}
              </span>
            </div>
          </div>

          {nav}

          <div className="text-xs text-gray-500 px-2">
            Astuce : les accès sont protégés par rôle. Si tu tapes une URL d’un autre rôle,
            tu seras redirigé automatiquement.
          </div>
        </aside>

        <main className="min-w-0 flex-1 space-y-6 p-4 sm:p-5 lg:p-6">
          <div
            className="
              sn-card sn-card-hover
              flex flex-col gap-4
              px-4 py-4
              sm:flex-row
              sm:items-center
              sm:justify-between
              sm:px-6
            "
          >
            <div className="flex min-w-0 items-start gap-3">
              {/* Bouton menu mobile */}
              <button
                type="button"
                onClick={() => setMobileMenuOpen(true)}
                className="
                  flex h-11 w-11 shrink-0
                  items-center justify-center
                  rounded-xl
                  border border-slate-200
                  bg-white
                  text-slate-700
                  shadow-sm
                  transition
                  hover:border-blue-200
                  hover:bg-blue-50
                  hover:text-blue-700
                  lg:hidden
                "
                aria-label="Ouvrir le menu"
                aria-expanded={mobileMenuOpen}
              >
                <svg
                  xmlns="http://www.w3.org/2000/svg"
                  viewBox="0 0 24 24"
                  fill="none"
                  stroke="currentColor"
                  strokeWidth="2"
                  strokeLinecap="round"
                  strokeLinejoin="round"
                  className="h-5 w-5"
                  aria-hidden="true"
                >
                  <line x1="4" x2="20" y1="6" y2="6" />
                  <line x1="4" x2="20" y1="12" y2="12" />
                  <line x1="4" x2="20" y1="18" y2="18" />
                </svg>
              </button>

              <div className="min-w-0">
                <div className="text-base font-semibold sm:text-lg">
                  Bonjour 👋{" "}
                  <span className="break-words text-gray-900">
                    {displayName}
                  </span>
                </div>

                <div className="mt-0.5 text-sm text-gray-500">
                  {rSubtitle}
                </div>

                {institutionName && (
                  <div className="mt-0.5 text-xs font-medium text-blue-600">
                    {institutionName}
                  </div>
                )}

                <div className="mt-0.5 text-xs text-gray-500">
                  {rSpace}
                </div>
              </div>
            </div>

            <div
              className="
                flex w-full items-center
                justify-between gap-3
                sm:w-auto
                sm:justify-end
              "
            >
              <div className="relative">
                <NotificationBell />

                {unreadCount > 0 && (
                  <span
                    className="
                      pointer-events-none
                      absolute -right-1 -top-1
                      flex h-5 min-w-5
                      items-center justify-center
                      rounded-full
                      border-2 border-white
                      bg-red-500 px-1
                      text-[9px] font-bold text-white
                      shadow-md
                    "
                  >
                    {unreadCount > 99 ? "99+" : unreadCount}
                  </span>
                )}
              </div>

              <div className="hidden text-right sm:block">
                <div className="text-sm font-medium">
                  {rLabel}
                </div>

                <div className="text-xs text-gray-500">
                  {user.isDemo ? "Mode démo" : "Compte réel"}
                </div>
              </div>

              <div
                className="
                  flex h-10 min-w-10
                  items-center justify-center
                  rounded-full
                  bg-blue-600 px-3
                  font-semibold text-white
                  shadow-sm
                "
              >
                {rInitial}
              </div>
            </div>
          </div>

          <Outlet />
        </main>
      </div>
      {showIncomingMessageAlert &&
        incomingAlert &&
        typeof document !== "undefined" &&
        createPortal(
          <div
            className="
              fixed bottom-6 right-6 z-[9999]
              w-[min(420px,calc(100vw-2rem))]
              overflow-hidden rounded-3xl
              border border-blue-100
              bg-white
              shadow-[0_24px_70px_rgba(15,23,42,0.25)]
            "
          >
            <div className="h-1 bg-gradient-to-r from-blue-600 via-indigo-500 to-violet-500" />

            <div className="p-5">
              <div className="flex items-start gap-4">
                <div
                  className="
                    flex h-12 w-12 shrink-0 items-center justify-center
                    rounded-2xl
                    bg-gradient-to-br from-blue-600 to-indigo-600
                    text-xl text-white
                    shadow-lg shadow-blue-200
                  "
                >
                  💬
                </div>

                <div className="min-w-0 flex-1">
                  <div className="flex items-start justify-between gap-3">
                    <div>
                      <div className="text-xs font-semibold uppercase tracking-wider text-blue-600">
                        Nouveau message
                      </div>

                      <div className="mt-1 text-base font-bold text-gray-900">
                        {incomingAlert.senderName}
                      </div>
                    </div>

                    <button
                      type="button"
                      onClick={dismissIncomingAlert}
                      className="
                        flex h-8 w-8 shrink-0 items-center justify-center
                        rounded-full text-gray-400
                        transition hover:bg-gray-100 hover:text-gray-700
                      "
                      aria-label="Fermer l’alerte"
                    >
                      ×
                    </button>
                  </div>

                  <p className="mt-2 line-clamp-2 text-sm leading-6 text-gray-600">
                    {incomingAlert.body}
                  </p>

                  <div className="mt-4 flex flex-wrap gap-2">
                    <button
                      type="button"
                      className="
                        rounded-xl bg-blue-600
                        px-4 py-2
                        text-sm font-semibold text-white
                        shadow-sm transition
                        hover:bg-blue-700 hover:shadow-md
                      "
                      onClick={() => {
                        dismissIncomingAlert();
                        navigate(`${messagesUrl}?context=${incomingAlert.official ? "school" : "legacy"}&conversation=${encodeURIComponent(incomingAlert.conversationId)}`);
                      }}
                    >
                      Ouvrir la conversation
                    </button>

                    {canRequestBrowserNotifications && (
                      <button
                        type="button"
                        className="
                          rounded-xl border border-gray-200
                          bg-white px-3 py-2
                          text-xs font-medium text-gray-600
                          transition
                          hover:border-blue-200
                          hover:bg-blue-50
                          hover:text-blue-700
                        "
                        onClick={() => {
                          void requestBrowserNotificationPermission();
                        }}
                      >
                        🔔 Activer les alertes système
                      </button>
                    )}
                  </div>
                </div>
              </div>
            </div>
          </div>,
          document.body,
        )}
    </div>
  );
}
