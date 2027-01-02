import SchoolDocumentsPage from "@/features/school-documents/pages/SchoolDocumentsPage";
import VerifySchoolDocumentPage from "@/features/school-documents/pages/VerifySchoolDocumentPage";
// src/routes/router.tsx
import React from "react";
import { createBrowserRouter, Navigate } from "react-router-dom";

import AuthLayout from "../layouts/AuthLayout";
import DashboardLayout from "../layouts/DashboardLayout";
import LoginPage from "../features/auth/pages/LoginPage";

import { ProtectedRoute, RoleGate } from "./guards";


// Admin
import AdminDashboard from "../features/admin/pages/AdminDashboard";
import AdminUsers from "../features/admin/pages/AdminUsers";
import AdminClasses from "../features/admin/pages/AdminClasses";
import AdminSchoolnetSubscriptions from "@/features/admin/pages/AdminSchoolnetSubscriptions";
import AdminContent from "../features/admin/pages/AdminContent";
import AdminSettings from "../features/admin/pages/AdminSettings";
import AdminSchoolYears from "@/features/admin/pages/AdminSchoolYears";
import AdminAcademicSubjects from "@/features/admin/pages/AdminAcademicSubjects";
import AdminSchools from "@/features/admin/pages/AdminSchools";
import AdminSchoolInvitations from "@/features/admin/pages/AdminSchoolInvitations";
import LocalSchoolDashboard from "@/features/schools/pages/LocalSchoolDashboard";
import LocalSchoolClasses from "@/features/schools/pages/LocalSchoolClasses";
import LocalSchoolTeachers from "@/features/schools/pages/LocalSchoolTeachers";
import LocalSchoolStudents from "@/features/schools/pages/LocalSchoolStudents";
import LocalSchoolAssignments from "@/features/schools/pages/LocalSchoolAssignments";
import LocalSchoolPedagogy from "@/features/schools/pages/LocalSchoolPedagogy";
import LocalSchoolAttendanceOverview from "@/features/schools/pages/LocalSchoolAttendanceOverview";
import LocalSchoolOfficialReportReadiness from "@/features/schools/pages/LocalSchoolOfficialReportReadiness";
import LocalSchoolOfficialReportSpecimen from "@/features/schools/pages/LocalSchoolOfficialReportSpecimen";
import LocalSchoolBulletinApprovalLab from "@/features/schools/pages/LocalSchoolBulletinApprovalLab";
import SchoolnetV2FamilyLabGate from "@/features/official-documents/pages/SchoolnetV2FamilyLabGate";
import HostedPublicationPilotGate from "@/features/official-documents/pages/HostedPublicationPilotGate";
import R25PublicationGate from "@/features/official-documents/pages/R25PublicationGate";
import LocalSchoolAssessmentSupervision from "@/features/schools/pages/LocalSchoolAssessmentSupervision";
import LocalSchoolGradeConfiguration from "@/features/schools/pages/LocalSchoolGradeConfiguration";
import LocalSchoolOfficialGeneralAverages from "@/features/schools/pages/LocalSchoolOfficialGeneralAverages";
import LocalSchoolAcademicSubjects from "@/features/schools/pages/LocalSchoolAcademicSubjects";
import LocalSchoolCourses from "@/features/schools/pages/LocalSchoolCourses";
import LocalSchoolTimetablePage from "@/features/timetable/pages/LocalSchoolTimetablePage";
import AdminAverages from "@/features/admin/pages/AdminAverages";
import AdminPublicSite from "@/features/admin/pages/AdminPublicSite";
import AdminAttendance from "@/features/admin/pages/AdminAttendance";
import AdminTimetable from "@/features/admin/pages/AdminTimetable";
import AdminRooms from "@/features/admin/pages/AdminRooms";
import AdminReportCards from "@/features/admin/pages/AdminReportCards";
import AdminEnrollments from "@/features/admin/pages/AdminEnrollments";
import AdminYearRollover from "@/features/admin/pages/AdminYearRollover";
import EnrollmentRecordsPage from "@/features/enrollments/pages/EnrollmentRecordsPage";
import AdminEnrollmentRequests from "@/features/admin/pages/AdminEnrollmentRequests";


// Teacher
import TeacherCourses from "../features/teacher/pages/TeacherCourses";
import TeacherClasses from "../features/teacher/pages/TeacherClasses";
import TeacherAssessments from "../features/teacher/pages/TeacherAssessments";
import TeacherAssessmentCreate from "../features/teacher/pages/TeacherAssessmentCreate";
import TeacherAssessmentDetail from "../features/teacher/pages/TeacherAssessmentDetail";
import TeacherOfficialCorrections from "@/features/teacher/pages/TeacherOfficialCorrections";
import TeacherAssessmentEdit from "../features/teacher/pages/TeacherAssessmentEdit";
import TeacherGrading from "../features/teacher/pages/TeacherGrading";
import TeacherGradingDetail from "../features/teacher/pages/TeacherGradingDetail";
import TeacherCourseDetail from "../features/teacher/pages/TeacherCourseDetail";
import TeacherDashboard from "@/features/teacher/pages/TeacherDashboard";
import TeacherAverages from "@/features/teacher/pages/TeacherAverages";
import TeacherAveragesHub from "@/features/teacher/pages/TeacherAveragesHub";
import TeacherOfficialAverages from "@/features/teacher/pages/TeacherOfficialAverages";
import TeacherCoefficients from "@/features/teacher/pages/TeacherCoefficients";
import TeacherReportCards from "@/features/teacher/pages/TeacherReportCards";
import TeacherBulletinPreparation from "@/features/teacher/pages/TeacherBulletinPreparation";
import LocalSchoolBulletinConsultation from "@/features/schools/pages/LocalSchoolBulletinConsultation";
import TeacherAttendance from "@/features/teacher/pages/TeacherAttendance";
import TeacherTimetable from "@/features/teacher/pages/TeacherTimetable";

// Student
import StudentCourses from "../features/student/pages/StudentCourses";
import StudentHomework from "../features/student/pages/StudentHomework";
import StudentProgress from "../features/student/pages/StudentProgress";
import StudentAverages from "../features/student/pages/StudentAverages";
import StudentReportCards from "@/features/student/pages/StudentReportCards";
import StudentAssessments from "../features/student/pages/StudentAssessments";
import StudentAssessmentTake from "../features/student/pages/StudentAssessmentTake";
import StudentAssessmentResult from "../features/student/pages/StudentAssessmentResult";
import StudentCourseDetail from "../features/student/pages/StudentCourseDetail";
import StudentSchoolCourseDetail from "@/features/student/pages/StudentSchoolCourseDetail";
import StudentSchoolAssessmentPreview from "@/features/student/pages/StudentSchoolAssessmentPreview";
import StudentSchoolAssessmentTake from "@/features/student/pages/StudentSchoolAssessmentTake";
import StudentAssessmentDetails from "../features/student/pages/StudentAssessmentDetails";
import StudentHomeworkDetail from "../features/student/pages/StudentHomeworkDetail";
import StudentDashboard from "@/features/student/pages/StudentDashboard";
import StudentAttendance from "@/features/student/pages/StudentAttendance";
import StudentTimetable from "@/features/student/pages/StudentTimetable";

// Parent
import ParentSchoolInformationPage from "@/features/parent/pages/ParentSchoolInformationPage";
import ParentHome from "../features/parent/pages/ParentHome";
import ParentChildren from "../features/parent/pages/ParentChildren";
import ParentDeadlines from "../features/parent/pages/ParentDeadlines";
import ParentResults from "../features/parent/pages/ParentResults";
import ParentResultsDetail from "../features/parent/pages/ParentResultsDetail";
import ParentAverages from "../features/parent/pages/ParentAverages";
import ParentReportCards from "@/features/parent/pages/ParentReportCards";
import ParentAttendance from "@/features/parent/pages/ParentAttendance";
import ParentTimetable from "@/features/parent/pages/ParentTimetable";

import AppIndexRedirect from "./AppIndexRedirect";


import PublicLayout from "../layouts/PublicLayout";
import PublicHome from "../features/public/pages/PublicHome";
import PublicLibrary from "../features/public/pages/PublicLibrary";
import GuidesPage from "../features/public/pages/GuidesPage";
import PublicLevels from "../features/public/pages/PublicLevels";
import PublicPricing from "../features/public/pages/PublicPricing";
import PublicAbout from "../features/public/pages/PublicAbout";
import PublicContact from "../features/public/pages/PublicContact";
import PublicInformationPage from "@/features/public/pages/PublicInformationPage";
import { informationPages } from "@/features/public/lib/informationPages";
import PublicEnrollmentRequest from "@/features/public/pages/PublicEnrollmentRequest";
import MessagingPage from "../features/messages/pages/MessagingPage";
import ClassFeedPage from "@/features/class-posts/pages/ClassFeedPage";
import ObservationsPage from "@/features/school-life/pages/ObservationsPage";
import { TEST_FINANCE_UI_AVAILABLE, realFinancePaths } from "@/features/school-finance/lib/financeMode";
import SchoolTariffsPage from "@/features/school-finance/pages/SchoolTariffsPage";
import SchoolClaimsPage from "@/features/school-finance/pages/SchoolClaimsPage";
import SchoolPaymentsPage from "@/features/school-finance/pages/SchoolPaymentsPage";
import SchoolFinancialControlPage from "@/features/school-finance/pages/SchoolFinancialControlPage";
import DisciplinePolicyPage from "@/features/school-life/pages/DisciplinePolicyPage";
import FollowupDashboardPage from "@/features/school-life/pages/FollowupDashboardPage";
import IncidentsPage from "@/features/school-life/pages/IncidentsPage";
import MyProfile from "@/features/profile/pages/MyProfile";
import NotificationsPage from "@/features/notifications/pages/NotificationsPage";
import LiveSessionsPage from "@/features/live/pages/LiveSessionsPage";
import ParentLiveSessionsPage from "@/features/live/pages/ParentLiveSessionsPage";
import LiveRoomPage from "@/features/live/pages/LiveRoomPage";
import ForgotPasswordPage from "@/features/auth/pages/ForgotPasswordPage";
import ResetPasswordPage from "@/features/auth/pages/ResetPasswordPage";

export const router = createBrowserRouter([
  {
    path: "/",
    element: <PublicLayout />,
    children: [
      { index: true, element: <PublicHome /> },
      { path: "bibliotheque", element: <PublicLibrary /> },
      { path: "guides", element: <GuidesPage /> },
      { path: "niveaux", element: <PublicLevels /> },
      { path: "tarifs", element: <PublicPricing /> },
      { path: "a-propos", element: <PublicAbout /> },
      { path: "contact", element: <PublicContact /> },
      ...informationPages.map(page => ({ path: page.slug, element: <PublicInformationPage slug={page.slug} /> })),
      { path: "inscription", element: <PublicEnrollmentRequest /> },
      { path: "verifier-document", element: <VerifySchoolDocumentPage /> },
    ],
  },

  {
    path: "/auth",
    element: <AuthLayout />,
    children: [
      { path: "login", element: <LoginPage /> },
      { path: "forgot-password", element: <ForgotPasswordPage /> },
      { path: "reset-password", element: <ResetPasswordPage /> },
    ],
  },

  {
    path: "/app",
    element: <ProtectedRoute />,
    children: [
      {
        element: <DashboardLayout />,
        children: [
          { index: true, element: <AppIndexRedirect /> },

          { path: "forbidden", element: <div className="sn-card p-6">⛔ Accès interdit</div> },

          { path: "profile", element: <MyProfile /> },
          { path: "guides", element: <GuidesPage inDashboard /> },
          { path: "notifications", element: <NotificationsPage /> },

          {
            element: <RoleGate allowed={["student"]} />,
            children: [
              {
                path: "student",
                element: <Navigate to="/app/student/dashboard" replace />,
              },

              {
                path: "student/dashboard",
                element: <StudentDashboard />,
              },

              { path: "student/enrollments", element: <EnrollmentRecordsPage /> },
              { path: "student/documents", element: <SchoolDocumentsPage /> },
              { path: "student/bulletins-v2-lab", element: <SchoolnetV2FamilyLabGate viewerRole="student" /> },
              { path: "student/published-bulletins", element: <HostedPublicationPilotGate viewerRole="student" /> },
              { path: "student/r25-bulletins", element: <R25PublicationGate role="student" /> },

              {
                path: "student/courses",
                element: <StudentCourses />,
              },
              { path: "student/school-courses", element: <Navigate to="/app/student/courses?tab=official" replace /> },
              { path: "student/school-courses/:courseId", element: <StudentSchoolCourseDetail /> },
              { path: "student/school-courses/:courseId/assessments/:assessmentId", element: <StudentSchoolAssessmentPreview /> },
              { path: "student/school-courses/:courseId/assessments/:assessmentId/take", element: <StudentSchoolAssessmentTake /> },

              { path: "student/live", element: <LiveSessionsPage /> },
              { path: "student/live/:sessionId", element: <LiveRoomPage /> },

              {
                path: "student/courses/:courseId",
                element: <StudentCourseDetail />,
              },

              {
                path: "student/quiz",
                element: (
                  <StudentAssessments
                    key="student-quiz"
                    initialFilter="Quiz"
                  />
                ),
              },

              {
                path: "student/homework",
                element: <StudentHomework />,
              },

              {
                path: "student/exams",
                element: (
                  <StudentAssessments
                    key="student-exams"
                    initialFilter="Examen"
                  />
                ),
              },

              {
                path: "student/progress",
                element: <StudentProgress />,
              },

              {
                path: "student/attendance",
                element: <StudentAttendance />,
              },

              {
                path: "student/timetable",
                element: <StudentTimetable />,
              },

              {
                path: "student/averages",
                element: <StudentAverages />,
              },

              {
                path: "student/report-cards",
                element: <StudentReportCards />,
              },

              {
                path: "student/messages",
                element: <MessagingPage />,
              },

              {
                  path: "student/class-feed",
                  element: <ClassFeedPage />,
              },

              // Route conservée pour compatibilité avec les liens existants.
              {
                path: "student/assessments",
                element: (
                  <StudentAssessments
                    key="student-assessments"
                    initialFilter="Tous"
                  />
                ),
              },

              {
                path: "student/assessments/:id",
                element: <StudentAssessmentTake />,
              },

              {
                path: "student/assessments/:id/result",
                element: <StudentAssessmentResult />,
              },

              {
                path: "student/assessments/:id/details",
                element: <StudentAssessmentDetails />,
              },

              {
                path: "student/homework/:id",
                element: <StudentHomeworkDetail />,
              },
            ],
          },

          {
            element: <RoleGate allowed={["parent"]} />,
            children: [
              {
                path: "parent",
                element: <Navigate to="/app/parent/dashboard" replace />,
              },

              {
                path: "parent/dashboard",
                element: <ParentHome />,
              },

              // Ancienne URL conservée pour ne casser aucun lien existant.
              {
                path: "parent/home",
                element: <Navigate to="/app/parent/dashboard" replace />,
              },

              { path: "parent/children", element: <ParentChildren /> },
              { path: "parent/school-information", element: <ParentSchoolInformationPage /> },
              { path: "parent/bulletins-v2-lab", element: <SchoolnetV2FamilyLabGate viewerRole="parent" /> },
              { path: "parent/published-bulletins", element: <HostedPublicationPilotGate viewerRole="parent" /> },
              { path: "parent/r25-bulletins", element: <R25PublicationGate role="parent" /> },
              { path: "parent/enrollments", element: <EnrollmentRecordsPage /> },
              { path: "parent/documents", element: <SchoolDocumentsPage /> },
              { path: "parent/live", element: <ParentLiveSessionsPage /> },
              { path: "parent/deadlines", element: <ParentDeadlines /> },
              { path: "parent/results", element: <ParentResults /> },
              { path: "parent/results/:id", element: <ParentResultsDetail /> },
              { path: "parent/averages", element: <ParentAverages /> },
              {
                path: "parent/report-cards",
                element: <ParentReportCards />,
              },
              {
                path: "parent/attendance",
                element: <ParentAttendance />,
              },

              {
                path: "parent/timetable",
                element: <ParentTimetable />,
              },

              { path: "parent/messages", element: <MessagingPage />, },
              { path: "parent/class-feed", element: <ClassFeedPage />, },
            ],
          },

          {
            element: <RoleGate allowed={["teacher"]} />,
            children: [
              {
                path: "teacher",
                element: <Navigate to="/app/teacher/dashboard" replace />,
              },

              {
                path: "teacher/dashboard",
                element: <TeacherDashboard />,
              },

              { path: "teacher/courses", element: <TeacherCourses /> },
              { path: "teacher/live", element: <LiveSessionsPage /> },
              { path: "teacher/live/:sessionId", element: <LiveRoomPage /> },
              {
                path: "teacher/courses/:courseId",
                element: <TeacherCourseDetail />,
              },

              { path: "teacher/classes", element: <TeacherClasses /> },
              { path: "teacher/observations", element: <ObservationsPage /> },
              { path: "teacher/incidents", element: <IncidentsPage /> },
              {
                path: "teacher/attendance",
                element: <TeacherAttendance />,
              },

              {
                path: "teacher/timetable",
                element: <TeacherTimetable />,
              },

              {
                path: "teacher/assessments",
                element: <TeacherAssessments />,
              },
              {
                path: "teacher/assessments/new",
                element: <TeacherAssessmentCreate />,
              },
              {
                path: "teacher/assessments/:id",
                element: <TeacherAssessmentDetail />,
              },
              {
                path: "teacher/assessments/:id/edit",
                element: <TeacherAssessmentEdit />,
              },
              {
                path: "teacher/assessments/:id/official-corrections",
                element: <TeacherOfficialCorrections />,
              },

              { path: "teacher/grading", element: <TeacherGrading /> },
              {
                path: "teacher/grading/:id",
                element: <TeacherGradingDetail />,
              },
              {
                path: "teacher/averages",
                element: <TeacherAveragesHub />,
              },
              // Legacy direct URL retained: never alter the V1 average engine.
              { path: "teacher/averages/free", element: <TeacherAverages /> },
              { path: "teacher/official-averages", element: <TeacherOfficialAverages /> },
              { path: "teacher/coefficients", element: <TeacherCoefficients /> },
              {
                path: "teacher/report-cards",
                element: <TeacherReportCards />,
              },
              { path: "teacher/bulletin-preparation", element: <TeacherBulletinPreparation /> },
              { path: "teacher/r25-pedagogical", element: <R25PublicationGate role="teacher" pedagogical /> },
              {
                path: "teacher/messages",
                element: <MessagingPage />,
              },
              {
                path: "teacher/class-feed",
                element: <ClassFeedPage />,
              },
            ],
          },

          {
            element: <RoleGate allowed={["school_admin"]} />,
            children: [
              { path: "school", element: <Navigate to="/app/school/dashboard" replace /> },
              { path: "school/dashboard", element: <LocalSchoolDashboard /> },
              { path: "school/messages", element: <MessagingPage /> },
              { path: "school/class-feed", element: <ClassFeedPage /> },
              { path: "school/observations", element: <ObservationsPage /> },
              { path: "school/incidents", element: <IncidentsPage /> },
              { path: "school/life-followup", element: <FollowupDashboardPage /> },
              { path: "school/disciplinary-policy", element: <DisciplinePolicyPage /> },
              { path: "school/fee-tariffs", element: TEST_FINANCE_UI_AVAILABLE ? <SchoolTariffsPage key="test-tariffs" /> : <Navigate to={realFinancePaths.tariffs} replace /> },
              { path: "school/finance-real/tariffs", element: <SchoolTariffsPage key="real-tariffs" mode="REAL" /> },
              { path: "school/documents", element: <SchoolDocumentsPage /> },
              { path: "school/fee-claims", element: TEST_FINANCE_UI_AVAILABLE ? <SchoolClaimsPage key="test-claims" /> : <Navigate to={realFinancePaths.claims} replace /> },
              { path: "school/finance-real/claims", element: <SchoolClaimsPage key="real-claims" mode="REAL" /> },
              { path: "school/fee-payments", element: TEST_FINANCE_UI_AVAILABLE ? <SchoolPaymentsPage key="test-payments" /> : <Navigate to={realFinancePaths.payments} replace /> },
              { path: "school/finance-real/payments", element: <SchoolPaymentsPage key="real-payments" mode="REAL" /> },
              { path: "school/financial-control", element: TEST_FINANCE_UI_AVAILABLE ? <SchoolFinancialControlPage key="test-control" /> : <Navigate to={realFinancePaths.control} replace /> },
              { path: "school/finance-real/control", element: <SchoolFinancialControlPage key="real-control" mode="REAL" /> },
              { path: "school/classes", element: <LocalSchoolClasses /> },
              { path: "school/teachers", element: <LocalSchoolTeachers /> },
              { path: "school/students", element: <LocalSchoolStudents /> },
              { path: "school/assignments", element: <LocalSchoolAssignments /> },
              { path: "school/pedagogy", element: <LocalSchoolPedagogy /> },
              { path: "school/attendance", element: <LocalSchoolAttendanceOverview /> },
              { path: "school/report-readiness", element: <LocalSchoolOfficialReportReadiness /> },
              { path: "school/bulletin-consultation", element: <LocalSchoolBulletinConsultation /> },
              { path: "school/bulletin-publication", element: <HostedPublicationPilotGate viewerRole="school_admin" /> },
              { path: "school/report-specimen", element: <LocalSchoolOfficialReportSpecimen /> },
              { path: "school/approval-lab", element: <LocalSchoolBulletinApprovalLab /> },
              { path: "school/courses", element: <LocalSchoolCourses /> },
              { path: "school/rooms", element: <LocalSchoolTimetablePage mode="rooms" /> },
              { path: "school/timetable", element: <LocalSchoolTimetablePage mode="timetable" /> },
               { path: "school/assessments", element: <LocalSchoolAssessmentSupervision /> },
              { path: "school/academic-subjects", element: <LocalSchoolAcademicSubjects /> },
              { path: "school/grading-settings", element: <LocalSchoolGradeConfiguration /> },
              { path: "school/r25-publication-settings", element: <R25PublicationGate role="school_admin" /> },
              { path: "school/r25-publication", element: <R25PublicationGate role="school_admin" operator /> },
              { path: "school/r25-pedagogical", element: <R25PublicationGate role="school_admin" pedagogical /> },
               { path: "school/official-general-averages", element: <LocalSchoolOfficialGeneralAverages /> },
            ],
          },

          {
            element: <RoleGate allowed={["admin"]} />,
            children: [
              { path: "admin", element: <Navigate to="/app/admin/dashboard" replace /> },
              { path: "admin/dashboard", element: <AdminDashboard /> },
              { path: "admin/users", element: <AdminUsers /> },
              { path: "admin/schools", element: <AdminSchools /> },
              { path: "admin/r25-publication-settings", element: <R25PublicationGate role="admin" /> },
              { path: "admin/r25-publication-access", element: <R25PublicationGate role="admin" administration /> },
              { path: "admin/school-invitations", element: <AdminSchoolInvitations /> },
              { path: "admin/classes", element: <AdminClasses /> },
              { path: "admin/subscriptions", element: <AdminSchoolnetSubscriptions /> },
              { path: "admin/live", element: <LiveSessionsPage />,},
              { path: "admin/enrollments", element: <AdminEnrollments />,},
              { path: "admin/year-rollover", element: <AdminYearRollover />,},
              { path: "admin/enrollment-requests", element: <AdminEnrollmentRequests /> },
              { path: "admin/attendance", element: <AdminAttendance />, },
              { path: "admin/timetable",  element: <AdminTimetable />, },
              { path: "admin/rooms", element: <AdminRooms />, },
              { path: "admin/school-years", element: <AdminSchoolYears />, },
              { path: "admin/academic-subjects", element: <AdminAcademicSubjects /> },
              { path: "admin/averages", element: <AdminAverages /> },
              { path: "/app/admin/report-cards", element: <AdminReportCards />, },
              { path: "admin/messages", element: <MessagingPage />,},
              { path: "admin/class-feed", element: <ClassFeedPage />, },
              { path: "admin/content", element: <AdminContent /> },
              { path: "admin/public-site", element: <AdminPublicSite /> },
              { path: "admin/settings", element: <AdminSettings /> },
            ],
          },
        ],
      },
    ],
  },

  { path: "*", element: <div className="p-6">404</div> },
]);
