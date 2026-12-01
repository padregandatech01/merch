import {createClient} from "@/lib/supabase/server";
import {saveFulfillment} from "@/app/actions/orders";
import SubmitButton from "@/app/components/feedback/submit-button";
type Allocation={id:string;sku:string;lot:string;units:number;events:{id:string;kind:string;units:number;at:string}[]};
export default async function StockWork({order}:{order:string}){
 const db=await createClient();const {data,error}=await db.rpc("merch_work_allocations",{p_order:order});
 if(error) return <p role="alert">Warehouse actions are unavailable.</p>;
 const allocations:Allocation[]=data??[];if(!allocations.length)return null;
 return <section className="sr-card"><h2>Fulfillment</h2>{allocations.map(a=><details key={a.id}><summary>{a.sku} · Lot {a.lot} · {a.units} units</summary>
  <form action={saveFulfillment} className="sp-form">
   <input type="hidden" name="order" value={order}/><input type="hidden" name="key" value={crypto.randomUUID()}/><input type="hidden" name="allocation" value={a.id}/>
   <label>Action<select name="kind"><option value="dispatch">Record dispatch</option><option value="delivery">Confirm delivery</option><option value="delivery_failed">Report failed delivery</option>
    <option value="return_inspected">Receive inspected return into quarantine</option><option value="return_restock">Release inspected return for resale</option>
    <option value="cancel_unshipped">Cancel unshipped units</option></select></label>
   <label>Original event<select name="parent"><option value="">New dispatch or cancellation</option>{a.events.filter(e=>["dispatch","delivery","return_inspected"].includes(e.kind)).map(e=><option value={e.id} key={e.id}>{e.kind} · {e.units} units · {e.at}</option>)}</select></label>
   <label>Units<input name="quantity" type="number" defaultValue={1} min={1} max={a.units} required/></label>
   <label>Actual time in the Philippines<input name="occurred" type="datetime-local" required/></label>
   <label>Carrier tracking reference for dispatch<input name="tracking" maxLength={160}/></label>
   <label>Verified evidence reference<input name="evidence" maxLength={200} required/></label>
   <SubmitButton pendingLabel="Recording…">Record warehouse event</SubmitButton>
  </form></details>)}</section>;
}
