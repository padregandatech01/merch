import {createClient} from "@/lib/supabase/server";
import "./school-samples.css";
type Sample={id:string;title:string;summary:string;slug:string;kind:string;content:unknown};
export default async function SchoolSamples({search}:{search:string}){
 const db=await createClient();
 const {data,error}=await db.rpc("school_customer_samples",{p_query:search});
 if(error||!Array.isArray(data)||!data.length)return null;
 const rows=data as Sample[];
 return <section className="sr-card school-samples" aria-label="School demo previews"><header><p className="school-tag">School demonstration · Free preview</p><h2>Product design preview</h2><p>Original product artwork, separate from purchasable stock. Not a commercial release.</p></header>
 {rows.map(s=><article key={s.id}><h3>{s.title}</h3><p>{s.summary}</p><Preview sample={s}/></article>)}</section>;
}
function Preview({sample}:{sample:Sample}){
 const c=sample.content as {scene?:string;caption?:string}|null;
 if(sample.kind!=="art"||c?.scene!=="north-pier")return <p>Preview unavailable.</p>;
 return <figure className="school-art"><svg className="school-scene" viewBox="0 0 480 600" role="img" aria-label="North Pier original art print with a golden sun and dark coastal pier">
 <rect width="480" height="600" fill="#eddfc8"/><rect x="34" y="34" width="412" height="460" rx="2" fill="#bc7755"/><circle cx="330" cy="157" r="72" fill="#f4c46a"/><path d="M34 278L132 195 230 267 314 223 446 270V494H34Z" fill="#557b78"/><path d="M34 331Q140 304 245 336T446 325V494H34Z" fill="#244d56"/><path d="M34 397Q128 362 237 407T446 388V494H34Z" fill="#18383c"/><path d="M55 494L244 319 281 323 139 494Z" fill="#4a3029"/><path d="M91 462L123 470M143 414L172 420M192 366L222 372" stroke="#c19b70" strokeWidth="5"/><path d="M132 449V380M203 388V334M265 344V290" stroke="#4a3029" strokeWidth="8"/><path d="M132 380L265 290" stroke="#4a3029" strokeWidth="6"/><text x="240" y="545" textAnchor="middle" fill="#18383c" fontSize="30" letterSpacing="7" fontFamily="serif">NORTH PIER</text><text x="240" y="570" textAnchor="middle" fill="#4a3029" fontSize="11" letterSpacing="3" fontFamily="sans-serif">COASTAL STUDIES · 01</text></svg><figcaption>{c.caption}</figcaption></figure>;
}
