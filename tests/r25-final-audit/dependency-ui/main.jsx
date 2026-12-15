import React,{useState,useEffect,useRef} from "react";
import {createRoot} from "react-dom/client";
import {MemoryRouter,Routes,Route,Link,useNavigate} from "react-router-dom";
import katex from "katex";
import "katex/dist/katex.min.css";
import RichTextEditor from "@/components/editor/RichTextEditor";
import SafeRichText from "@/components/editor/SafeRichText";
import "@/index.css";
if(!import.meta.env.DEV||location.origin!=="http://127.0.0.1:5181")throw Error("DEPENDENCY_SMOKE_LOOPBACK_ONLY");
function Formula(){
 const ref=useRef(null);
 useEffect(()=>{katex.render("\\frac{1}{2}+\\sqrt{4}",ref.current,{throwOnError:true,trust:false});},[]);
 return <section aria-label="Formule KaTeX" ref={ref}/>;
}
function Lab(){
 const [value,setValue]=useState("<p>Consigne fictive</p>"),[editable,setEditable]=useState(true),navigate=useNavigate();
 return <main className="mx-auto max-w-3xl space-y-4 p-4">
  <h1>Laboratoire des dépendances — données fictives</h1>
  <nav><Link to="/editor">Éditeur</Link>{" · "}<Link to="/formula">Formule</Link>{" · "}<button onClick={()=>navigate(-1)}>Retour</button></nav>
  <Routes>
   <Route path="/editor" element={<>
    <button onClick={()=>setEditable(v=>!v)}>{editable?"Verrouiller":"Déverrouiller"}</button>
    <button onClick={()=>setValue("<p><strong>Texte rechargé</strong></p>")}>Recharger une consigne</button>
    <section aria-label="Éditeur réel"><RichTextEditor value={value} onChange={setValue} editable={editable}/></section>
    <section aria-label="Aperçu sécurisé"><SafeRichText value={value}/></section>
    <section aria-label="Contenu non fiable"><SafeRichText value={'<p>Texte conservé <a href="javascript:void(0)" onclick="void(0)">lien</a><script>contenu supprimé</script><img src="data:,ignored"></p>'}/></section>
   </>}/>
   <Route path="/formula" element={<Formula/>}/>
  </Routes>
 </main>;
}
createRoot(document.getElementById("root")).render(<MemoryRouter initialEntries={["/editor"]}><Lab/></MemoryRouter>);
