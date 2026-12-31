import {NavLink} from "react-router-dom";
import {realFinancePaths} from "../lib/financeMode";
export default function RealFinanceNavigation() {
 return <nav aria-label="Finances réelles" className="flex flex-wrap gap-2 mt-3">
  {([[realFinancePaths.tariffs,"Barèmes"],[realFinancePaths.claims,"Créances"],[realFinancePaths.payments,"Encaissements"],[realFinancePaths.control,"Suivi financier"]]).map(([path,label])=><NavLink key={path} to={path} className={({isActive})=>"rounded-lg px-3 py-2 text-sm font-semibold "+(isActive?"bg-blue-700 text-white":"bg-white border border-slate-200 text-blue-800")}>{label}</NavLink>)}
 </nav>;
}
