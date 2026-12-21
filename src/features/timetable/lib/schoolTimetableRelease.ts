// Explicit build-time release switches. Never use environment/client parameters.
// S4-E.1.7: enable both only after the atomic SQL package passes qualification.
// The V2 UI cannot be enabled unless the legacy RPC transport is selected.
export const SCHOOL_TIMETABLE_LEGACY_RPC_READY: boolean = true;
const SCHOOL_TIMETABLE_V2_REQUESTED: boolean = true;
export const SCHOOL_TIMETABLE_RELEASED: boolean =
  SCHOOL_TIMETABLE_LEGACY_RPC_READY && SCHOOL_TIMETABLE_V2_REQUESTED;
