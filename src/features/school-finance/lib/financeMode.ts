// Real mode is a separate, server-authorized register. TEST flags cannot open it.
export type FinanceMode = "TEST" | "REAL";
export function realFinanceTarget(url: string) {
 return ["https://anttmbhaphkhmkoqsofd.supabase.co","https://onqlsvphmrqhelislpry.supabase.co"].includes(url.replace(/\/$/,""));
}
const financeTargetUrl = String(import.meta.env?.VITE_SUPABASE_URL ?? "");
export const REAL_FINANCE_AVAILABLE = realFinanceTarget(financeTargetUrl);
// The demonstration screens are only navigable in the isolated sandbox.
export function testFinanceUiTarget(url: string) {
 return url.replace(/\/$/,"") === "https://onqlsvphmrqhelislpry.supabase.co";
}
export const TEST_FINANCE_UI_AVAILABLE = testFinanceUiTarget(financeTargetUrl);
export function financeReleased(mode: FinanceMode | undefined, testReleased: boolean) {
 if (mode === "REAL") return REAL_FINANCE_AVAILABLE;
 return (mode === undefined || mode === "TEST") && testReleased;
}
export function financeRpc(name: string, mode: FinanceMode | undefined = "TEST") {
 if (!/^schoolnet_s7[a-f]_[a-z_]+$/.test(name)) throw new Error("Service financier invalide.");
 if (mode === "REAL") return name.replace("schoolnet_s7", "schoolnet_real_s7");
 if (mode !== "TEST") throw new Error("Registre financier invalide.");
 return name;
}
export const testFeeCode = /^(TEST|SBX|SPECIMEN|SIMULATION)/i;
export const testFeeLabel = /(^|[^\p{L}\p{N}])(TEST|SBX|SPECIMEN|SPÉCIMEN|SIMULATION)([^\p{L}\p{N}]|$)/iu;
export function validFinancialReference(ref: string, mode: FinanceMode) {
 return !ref || (mode === "REAL" ? !/^(TEST|REC-TEST|REC-SBX|SBX|SIMULATION)/i.test(ref) : ref.startsWith("TEST-"));
}
export const realFinancePaths = {
 tariffs: "/app/school/finance-real/tariffs", claims: "/app/school/finance-real/claims",
 payments: "/app/school/finance-real/payments", control: "/app/school/finance-real/control"
} as const;
export const realScopeClosed = "Gestion financière réelle non ouverte. Les tarifs officiels et le périmètre de l’établissement doivent être validés avant toute opération.";
