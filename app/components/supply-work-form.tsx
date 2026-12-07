"use client";

import { useActionState,useState } from "react";
import {useFormHistory} from "@/lib/portal/form-history";
import { saveSupplyWork } from "@/app/actions/supply-work";
import { displayValue, type SupplyProfile, type Values } from "@/lib/portal/supply-model";

export default function SupplyForm({ profile, item, invitation, revision, title, values, canSubmit }: {
  profile: SupplyProfile;
  item: string;
  invitation: string | null;
  revision: number;
  title: string;
  values: Values;
  canSubmit: boolean;
}) {
  const [result, action, saving] = useActionState(saveSupplyWork, { error: "" });

  const required=profile.fields.filter(f=>f.required);
  const [missing,setMissing]=useState(()=>required.filter(f=>!displayValue(f,values[f.key]).trim()).map(f=>f.label));
  const updateMissing=(form:HTMLFormElement)=>{const data=new FormData(form);setMissing(required.filter(f=>!String(data.get(f.key)??"").trim()).map(f=>f.label));};
  const history=useFormHistory(["title",...profile.fields.map(f=>f.key)],updateMissing);
  return <form className="sp-form" ref={history.ref} action={action} key={result.reset} onFocusCapture={e=>history.begin(e.currentTarget)} onChange={e=>{updateMissing(e.currentTarget);history.record(e.currentTarget);}} onSubmit={()=>history.clear()}>
    <input type="hidden" name="item" value={item} />
    <input type="hidden" name="invitation" value={invitation ?? ""} />
    <input type="hidden" name="expected" value={revision} />
    {result.error ? <p role="alert" className="sr-alert">{result.error}</p> : null}
    <label>Title<input name="title" required minLength={2} maxLength={160} defaultValue={result.attempted?.title ?? title} /></label>
    {profile.fields.map(field => {
      const value = result.attempted?.[field.key] ?? displayValue(field, values[field.key]);
      return <label key={field.key}>{field.label}
        {field.type === "choice"
          ? <select name={field.key} defaultValue={value}><option value="">Select</option>
              {Object.entries(field.choices ?? {}).map(([code, label]) => <option key={code} value={code}>{label}</option>)}
            </select>
          : field.type === "long"
            ? <textarea name={field.key} defaultValue={value} maxLength={field.maxLength} rows={3} />
            : field.type === "money" || field.type === "integer"
              ? <input name={field.key} type="number" min={field.type === "money" ? 0 : 1}
                  max={field.type === "money" ? "9999999999.99" : 999999999} step={field.type === "money" ? "0.01" : "1"} defaultValue={value} />
              : <input name={field.key} type={field.type === "date" ? "date" : "text"} maxLength={field.maxLength} defaultValue={value} />}
      </label>;
    })}
    {required.length>0&&<p role="status">{required.length-missing.length} of {required.length} required details entered. {missing.length?"Still needed: "+missing.join(", "):"Ready for validation when you submit."}</p>}
    <div className="sr-actions"><button type="button" disabled={saving||!history.undo} onClick={()=>history.step(-1)}>Undo edit</button><button type="button" disabled={saving||!history.redo} onClick={()=>history.step(1)}>Redo edit</button><small>Unsaved field changes only; saved revisions are not altered.</small></div>
    <div className="sr-actions">
      <button name="intent" value="draft" disabled={saving}>{saving ? "Saving…" : "Save draft"}</button>
      {canSubmit ? <button name="intent" value="submit" disabled={saving}>Submit for review</button> : null}
    </div>
  </form>;
}
