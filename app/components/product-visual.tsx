import {ImageOff} from "lucide-react";

type Props={id:string;title:string;category:string;kind?:string|null;className?:string;position?:number;showIllustration?:boolean};
export default function ProductVisual({id,title,category,kind,className="",position=1,showIllustration=true}:Props){
 const t=title.toLowerCase();const c=category.toLowerCase();
 if(kind==="photo")return <div className={"relative overflow-hidden bg-[#e8ece1] "+className}><img src={`/shop/${id}/media/${position}`} alt={title} className="h-full w-full object-contain" loading="lazy"/></div>;
 if(kind!=="demo_illustration")return <div className={"grid place-items-center bg-[#e8ece1] text-[#465c5e] "+className}><div className="flex flex-col items-center gap-2"><ImageOff size={28} aria-hidden="true"/><span className="text-xs">Photo unavailable</span></div></div>;
 const seed=Array.from(id).reduce((n,s)=>n+s.charCodeAt(0),0);
 const palette=t.includes("cloudline")?["#d7e2e4","#47616f","#d95b45"]:t.includes("saltwind")?["#e7dfc8","#2d6970","#e2a951"]:t.includes("orchard")?["#dbe5d2","#446447","#eab35e"]:["#e8dfd0","#204c50","#d89c47"];
 const [bg,ink,accent]=palette;const line="#243b3d";const motif=<><circle cx="0" cy="-12" r="17" fill={accent}/><path d="M-34 15 Q-16 -2 0 15 T34 15 M-28 24 Q-14 11 0 24 T28 24" fill="none" stroke={ink} strokeWidth="4" strokeLinecap="round"/><path d="M-11 4 V-20 H11 V4 M-15 -20 H15 M-15 4 H15" fill="none" stroke={ink} strokeWidth="3" strokeLinejoin="round"/></>;
 const print=(x:number,y:number,scale=1)=><g transform={`translate(${x} ${y}) scale(${scale})`}>{motif}</g>;
 const edge={stroke:line,strokeWidth:2,strokeLinejoin:"round" as const};
 let product:React.ReactNode;
 if(c==="apparel"||c==="cosplay"){
  if(t.includes("socks"))product=<g {...edge}><path d="M112 84 H164 V180 Q164 211 131 211 H102 Q85 211 85 194 Q85 181 112 170Z" fill="#f5edda"/><path d="M189 84 H241 V180 Q241 211 208 211 H179 Q162 211 162 194 Q162 181 189 170Z" fill={ink}/>{print(138,130,.45)}{print(215,130,.45)}</g>;
  else if(t.includes("scarf"))product=<g {...edge}><path d="M95 76 H235 V115 H170 V236 H122 V115 H95Z" fill={accent}/><path d="M125 220 H167 M125 230 H167" stroke={ink}/>{print(146,160,.5)}</g>;
  else if(t.includes("cap"))product=<g {...edge}><path d="M79 164 Q79 75 162 75 Q245 75 245 164Z" fill={ink}/><path d="M80 163 Q160 153 256 177 Q238 198 122 184Z" fill={accent}/>{print(162,127,.65)}</g>;
  else if(t.includes("apron"))product=<g {...edge}><path d="M135 80 Q160 45 185 80 L194 125 L225 230 H95 L126 125Z" fill={ink}/><path d="M109 158 L62 141 M211 158 L258 141" stroke={accent} strokeWidth="8"/>{print(160,158,1.1)}</g>;
  else product=<g {...edge}>{t.includes("hoodie")&&<path d="M120 91 Q108 39 160 42 Q212 39 200 91Z" fill={ink}/>}<path d={t.includes("vest")?"M123 76 L138 91 Q160 118 182 91 L197 76 L215 126 L202 230 H118 L105 126Z":"M118 77 L142 68 Q160 91 178 68 L202 77 L260 111 L235 151 L208 135 V230 H112 V135 L85 151 L60 111Z"} fill={t.includes("jacket")?"#69795a":t.includes("hoodie")?"#37546b":"#283b40"}/><path d="M142 68 Q160 91 178 68" fill="none" stroke="#e4e9dd"/>{t.includes("jacket")?<path d="M160 87 V230" stroke="#e4e9dd"/>:print(160,147,1.03)}</g>;
 }else if(c.includes("figures")){
  product=t.includes("train")?<g {...edge}><rect x="70" y="127" width="180" height="68" rx="14" fill={ink}/><rect x="90" y="140" width="45" height="29" rx="4" fill={bg}/><rect x="150" y="140" width="42" height="29" rx="4" fill={bg}/><rect x="206" y="140" width="29" height="29" fill={accent}/><circle cx="112" cy="199" r="17" fill={line}/><circle cx="210" cy="199" r="17" fill={line}/></g>:<g {...edge}><ellipse cx="160" cy="238" rx="68" ry="13" fill={ink}/><path d="M143 182 L139 227 H154 L160 187 L167 227 H183 L177 182" fill="#3a4c54"/><path d="M136 125 Q160 114 184 125 L195 184 H125Z" fill={ink}/><path d="M135 135 L103 167 M183 136 L214 153" stroke={ink} strokeWidth="13" strokeLinecap="round"/><circle cx="160" cy="91" r={t.includes("chibi")?42:32} fill="#f1d7bd"/><path d="M124 94 Q112 48 159 45 Q207 48 195 98 L182 72 L143 79Z" fill="#263b40"/><circle cx="149" cy="94" r="3" fill={line}/><circle cx="174" cy="94" r="3" fill={line}/><path d="M154 108 Q160 112 166 108" fill="none"/><rect x="206" y="150" width="23" height="33" rx="5" fill={accent}/></g>;
 }else if(c.includes("plush")){
  product=<g {...edge}><ellipse cx="160" cy="181" rx="68" ry="57" fill={accent}/>{t.includes("cat")?<><path d="M105 123 L108 76 L145 112 M175 112 L212 76 L215 123" fill={accent}/></>:<path d="M146 104 Q160 62 174 104" fill="none" stroke={ink} strokeWidth="8"/>}<circle cx="136" cy="158" r="5" fill={line}/><circle cx="184" cy="158" r="5" fill={line}/><path d="M151 177 Q160 186 169 177" fill="none"/><ellipse cx="116" cy="200" rx="20" ry="14" fill={accent}/><ellipse cx="204" cy="200" rx="20" ry="14" fill={accent}/>{t.includes("seal")&&<path d="M114 192 Q160 210 207 192" stroke={ink} strokeWidth="13"/>}</g>;
 }else if(c==="art prints"||c.includes("display")){
  product=<g {...edge}><rect x="91" y="54" width="138" height="187" rx="4" fill="#fff8e9"/><rect x="102" y="65" width="116" height="165" rx="2" fill={bg}/><circle cx="178" cy="106" r="29" fill={accent}/><path d="M102 168 L144 111 L175 160 L198 132 L218 161 V230 H102Z" fill={ink}/><path d="M102 184 Q137 163 160 188 T218 184 V230 H102Z" fill="#8fb1ac"/><path d="M112 201 Q146 185 172 202 T215 201" fill="none" stroke="#fff8e9" strokeWidth="3"/>{t.includes("stand")&&<ellipse cx="160" cy="243" rx="76" ry="11" fill={ink}/>}</g>;
 }else if(c.includes("drinkware")){
  product=t.includes("lunch")?<g {...edge}><rect x="70" y="107" width="180" height="105" rx="21" fill={ink}/><rect x="65" y="93" width="190" height="38" rx="16" fill={accent}/>{print(160,165,.85)}</g>:t.includes("mug")?<g {...edge}><path d="M210 102 Q275 90 256 163 Q246 185 210 184" fill="none" stroke={ink} strokeWidth="15"/><rect x="85" y="79" width="130" height="143" rx="19" fill="#fff8e9"/><ellipse cx="150" cy="80" rx="65" ry="13" fill={ink}/>{print(150,152,1.05)}</g>:<g {...edge}><rect x="115" y="65" width="90" height="175" rx="22" fill={t.includes("bottle")?"#b3d5d4":ink}/><rect x="128" y="45" width="64" height="26" rx="7" fill={accent}/>{print(160,150,.85)}</g>;
 }else if(c.includes("stationery")||c.includes("cards")){
  product=<g {...edge}><rect x="97" y="54" width="126" height="190" rx="6" fill={ink}/><rect x="108" y="65" width="104" height="168" rx="3" fill="#faf3dc"/>{print(160,135,1.1)}<path d="M126 187 H194 M126 199 H194 M126 211 H178" fill="none" stroke={accent} strokeWidth="3"/>{t.includes("puzzle")&&<path d="M160 65 V233 M108 148 H212" stroke={ink} strokeDasharray="5 4"/>}</g>;
 }else if(c.includes("tech")){
  product=t.includes("case")?<g {...edge}><rect x="111" y="49" width="98" height="199" rx="17" fill={ink}/><rect x="119" y="58" width="35" height="47" rx="8" fill={bg}/>{print(160,157,.9)}</g>:<g {...edge}><rect x="47" y="95" width="226" height="125" rx="14" fill={ink}/><rect x="54" y="102" width="212" height="111" rx="10" fill="none" stroke={accent} strokeDasharray="3 3"/>{print(160,157,1.6)}</g>;
 }else if(c.includes("home")){
  product=<g {...edge}><rect x="70" y="70" width="180" height="168" rx={t.includes("cushion")?29:8} fill={ink}/><rect x="82" y="82" width="156" height="144" rx="12" fill={bg}/>{print(160,151,1.5)}<path d="M83 216 H237" stroke={accent} strokeWidth="8"/></g>;
 }else{
  product=t.includes("tote")?<g {...edge}><path d="M120 103 V75 Q160 35 200 75 V103" fill="none" stroke={ink} strokeWidth="9"/><rect x="82" y="100" width="156" height="135" rx="9" fill="#f5edda"/>{print(160,161,1.3)}</g>:<g {...edge}><circle cx="160" cy="77" r="24" fill="none" stroke={ink} strokeWidth="9"/><path d="M160 100 V122" stroke={ink} strokeWidth="8"/><circle cx="160" cy="172" r="54" fill={accent}/>{print(160,169,1.05)}</g>;
 }
 return <div className={"relative overflow-hidden "+className} style={{background:bg}}>
  <svg viewBox="0 0 320 290" role="img" aria-label={title+" — illustrative mockup, not a photograph"} className="h-full w-full">
   <defs><radialGradient id={"light-"+id}><stop stopColor="#ffffff" stopOpacity=".68"/><stop offset="1" stopColor={bg}/></radialGradient></defs>
   <rect width="320" height="290" fill={`url(#light-${id})`}/><circle cx={seed%65+75} cy="65" r="100" fill="#ffffff" opacity=".12"/><ellipse cx="160" cy="246" rx="101" ry="14" fill={line} opacity=".12"/>{product}
  </svg>{showIllustration&&<span className="absolute bottom-2 right-2 rounded bg-white/90 px-2 py-1 text-[10px] font-medium text-[#465c5e]">Illustration</span>}
 </div>;
}
