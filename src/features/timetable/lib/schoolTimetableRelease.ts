// Explicit build-time release switches. Never use environment/client parameters.
// Set legacy RPC ready only in a coordinated E.1 SQL/frontend cutover.
// The V2 UI cannot be enabled unless the legacy RPC transport is selected.
export const SCHOOL_TIMETABLE_LEGACY_RPC_READY: boolean = false;
const SCHOOL_TIMETABLE_V2_REQUESTED: boolean = false;
export const SCHOOL_TIMETABLE_RELEASED: boolean =
  SCHOOL_TIMETABLE_LEGACY_RPC_READY && SCHOOL_TIMETABLE_V2_REQUESTED;
