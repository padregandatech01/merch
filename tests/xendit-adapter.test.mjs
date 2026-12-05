import assert from "node:assert/strict";
import {test} from "node:test";
import {readFileSync} from "node:fs";
import {createRequire} from "node:module";
import {runInNewContext} from "node:vm";
import ts from "typescript";
const native=createRequire(import.meta.url);
const order="572a9fd4-617c-4a64-8dd6-8c5ed2168ca0",requestId="pr-1102feb0-bb79-47ae-9d1e-e69394d3949c",paymentId="py-1402feb0-bb79-47ae-9d1e-e69394d3949c",captureId="cap-1502feb0-bb79-47ae-9d1e-e69394d3949c";
const reference="loxada-test-merch-"+order,host="https://checkout.xendit.co/fixture",paidAt=new Date(Date.now()-1000).toISOString();
const args={orderId:order,amountCentavos:20000,label:"Fixture",returnPath:"/portal/orders"};
function harness(){
 const env={VERCEL_ENV:"preview",XENDIT_TEST_ENABLED:"true",XENDIT_TEST_SECRET_KEY:"xnd_development_fixture_only",XENDIT_TEST_WEBHOOK_TOKEN:"fixture-token",XENDIT_TEST_DB_REF:"abcdefghijklmnopqrst",NEXT_PUBLIC_SUPABASE_URL:"https://abcdefghijklmnopqrst.supabase.co",APP_ORIGIN:"https://fixture.vercel.app",SUPABASE_SECRET_KEY:"fixture-only",V2_CHECKOUT_ENABLED:"true"};
 const calls=[],http=[];let claimed=false,bound=null,failCreate=false,matchOverride=null,ownerAllowed=true,snapshotState="awaiting_payment",snapshotAmount=20000;
 const create={payment_request_id:requestId,reference_id:reference,currency:"PHP",country:"PH",channel_code:"GCASH",request_amount:200,status:"REQUIRES_ACTION",actions:[{type:"REDIRECT_CUSTOMER",descriptor:"WEB_URL",value:host}]};
 const request={payment_request_id:requestId,reference_id:reference,type:"PAY",country:"PH",currency:"PHP",channel_code:"GCASH",capture_method:"AUTOMATIC",request_amount:200,status:"SUCCEEDED",latest_payment_id:paymentId};
 const payment={payment_id:paymentId,payment_request_id:requestId,reference_id:reference,status:"SUCCEEDED",type:"PAY",country:"PH",currency:"PHP",channel_code:"GCASH",capture_method:"AUTOMATIC",request_amount:200,captures:[{capture_amount:200,capture_id:captureId,capture_timestamp:paidAt}]};
 const db={rpc:async(name,params)=>{calls.push({name,params});if(name==="xendit_claim_checkout"){const data={new:!claimed,checkout_url:bound?host:null};claimed=true;return {data};}
 if(name==="xendit_bind_checkout"){bound=params.p_request;return {data:true};}
 if(name==="xendit_matches_checkout")return {data:matchOverride??(bound===params.p_request&&params.p_order===order&&params.p_amount===20000)};
 if(name==="merch_xendit_recovery_snapshot")return {data:ownerAllowed&&params.p_order===order?{state:snapshotState,request_id:bound,amount_centavos:snapshotAmount}:null};
 if(name==="merch_record_payment")return {data:"recorded"};throw Error("unexpected RPC "+name);}};
 const fetch=async(url,options)=>{http.push({url,options});assert.equal(new URL(url).origin,"https://api.xendit.co");assert.equal(options.headers["api-version"],"2024-11-11");if(options.method==="POST"){if(failCreate)throw Error("fixture timeout");return Response.json(create);}if(url.includes("/v3/payment_requests/"))return Response.json(request);return Response.json(payment);};
 function load(path,modules){const source=readFileSync(new URL("../"+path,import.meta.url),"utf8");const code=ts.transpileModule(source,{compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022}}).outputText;const exports={};runInNewContext(code,{exports,require:id=>{if(id in modules)return modules[id];if(id==="node:crypto")return native(id);throw Error("unexpected module "+id);},process:{env},fetch,Buffer,URL,Response,Request,AbortSignal,Date});return exports;}
 const adapter=load("lib/payments/xendit.ts",{"server-only":{},"@/lib/supabase/admin":{createAdminClient:()=>db}});
 const route=load("app/api/payments/xendit/route.ts",{"@/lib/payments/xendit":adapter});
 const callback=(token="fixture-token",body={event:"payment.capture",payment_id:paymentId,reference_id:reference})=>route.POST(new Request("https://fixture.vercel.app/api/payments/xendit",{method:"POST",headers:{"x-callback-token":token},body:JSON.stringify(body)}));
 const writes=()=>calls.filter(c=>c.name==="merch_record_payment");
 return {env,calls,http,writes,adapter,callback,create,payment,request,denyOwner:()=>{ownerAllowed=false;},state:v=>{snapshotState=v;},snapshotAmount:v=>{snapshotAmount=v;},timeout:()=>{failCreate=true;},match:v=>{matchOverride=v;}};
}
test("production and live DB references fail closed",async()=>{const h=harness();h.env.VERCEL_ENV="production";await assert.rejects(h.adapter.startXenditCheckout(args));assert.equal(h.http.length,0);h.env.VERCEL_ENV="preview";h.env.XENDIT_TEST_DB_REF="tmqtsurxfkbftnijxxot";h.env.NEXT_PUBLIC_SUPABASE_URL="https://tmqtsurxfkbftnijxxot.supabase.co";assert.equal(h.adapter.xenditSandboxReady(),false);assert.equal((await h.callback()).status,503);});
test("exact checkout converts centavos and reuses bound session",async()=>{const h=harness();assert.equal((await h.adapter.startXenditCheckout(args)).checkoutUrl,host);assert.equal((await h.adapter.startXenditCheckout(args)).checkoutUrl,host);assert.equal(h.http.length,1);const p=JSON.parse(h.http[0].options.body);assert.equal(p.request_amount,200);assert.equal(p.reference_id,reference);assert.equal(p.channel_code,"GCASH");});
test("unknown creation result holds claim",async()=>{const h=harness();h.timeout();await assert.rejects(h.adapter.startXenditCheckout(args));await assert.rejects(h.adapter.startXenditCheckout(args));assert.equal(h.http.length,1);});
test("wrong creation response cannot bind",async()=>{for(const patch of [{reference_id:"other"},{request_amount:201},{actions:[{type:"REDIRECT_CUSTOMER",descriptor:"WEB_URL",value:"https://xendit.co.evil.invalid/"}]}]){const h=harness();Object.assign(h.create,patch);await assert.rejects(h.adapter.startXenditCheckout(args));assert.equal(h.calls.some(c=>c.name==="xendit_bind_checkout"),false);}});
test("capture independently verified before source writer",async()=>{const h=harness();await h.adapter.startXenditCheckout(args);const r=await h.callback();assert.equal(r.status,200);assert.equal((await r.json()).status,"recorded");assert.equal(h.writes().length,1);assert.equal(h.http.at(-1).url,"https://api.xendit.co/v3/payments/"+paymentId);const p=h.writes()[0].params;assert.equal(p.p_amount,20000);assert.equal(p.p_provider,"xendit");assert.equal(p.p_currency,"PHP");});
test("wrong token, wrong reference, or non-capture cannot reach provider or ledger",async()=>{const h=harness();assert.equal((await h.callback("wrong")).status,401);assert.equal((await h.callback("fixture-token",{event:"payment.authorization",payment_id:paymentId,reference_id:reference})).status,422);assert.equal((await h.callback("fixture-token",{event:"payment.capture",payment_id:paymentId,reference_id:"loxada-test-other-"+order})).status,503);assert.equal(h.http.length,0);assert.equal(h.writes().length,0);});
test("mismatched verified provider evidence or local binding cannot record",async()=>{for(const patch of [{currency:"USD"},{status:"PENDING"},{payment_id:"wrong"},{request_amount:201},{captures:[]},{captures:[{capture_amount:200,capture_id:captureId,capture_timestamp:"invalid"}]}]){const h=harness();await h.adapter.startXenditCheckout(args);Object.assign(h.payment,patch);assert.equal((await h.callback()).status,503);assert.equal(h.writes().length,0);}const h=harness();await h.adapter.startXenditCheckout(args);h.match(false);assert.equal((await h.callback()).status,503);assert.equal(h.writes().length,0);});
test("replayed callback uses identical provider evidence and writer arguments",async()=>{const h=harness();await h.adapter.startXenditCheckout(args);assert.equal((await h.callback()).status,200);assert.equal((await h.callback()).status,200);const w=h.writes();assert.equal(w.length,2);assert.deepEqual(JSON.parse(JSON.stringify(w[0].params)),JSON.parse(JSON.stringify(w[1].params)));});

test("explicit school deployment uses exact existing database and test key only",async()=>{const h=harness();Object.assign(h.env,{VERCEL_ENV:"production",XENDIT_SCHOOL_DEPLOYMENT:"true",XENDIT_TEST_DB_REF:"tfxsrvmawifmymdhxltw",NEXT_PUBLIC_SUPABASE_URL:"https://tfxsrvmawifmymdhxltw.supabase.co",APP_ORIGIN:"https://merch-three-fawn.vercel.app"});assert.equal(h.adapter.xenditSandboxReady(),true);assert.equal((await h.adapter.startXenditCheckout(args)).checkoutUrl,host);h.env.XENDIT_TEST_SECRET_KEY="xnd_production_fixture";assert.equal(h.adapter.xenditSandboxReady(),false);h.env.XENDIT_TEST_SECRET_KEY="xnd_development_fixture";h.env.NEXT_PUBLIC_SUPABASE_URL="https://other.supabase.co";assert.equal(h.adapter.xenditSandboxReady(),false);});

test("documented cptr capture identifier accepted, malformed capture rejected",async()=>{const h=harness();await h.adapter.startXenditCheckout(args);h.payment.captures[0].capture_id=captureId.replace("cap-","cptr-");assert.equal((await h.callback()).status,200);assert.equal(h.writes().length,1);h.payment.captures[0].capture_id="cptr-"+"-".repeat(36);assert.equal((await h.callback()).status,503);assert.equal(h.writes().length,1);});

const actor="a1c84690-b093-4ca4-a5b8-e4ed652a159a";
test("recovery checks the same bound request and records exactly the callback evidence without another charge",async()=>{
 const h=harness();await h.adapter.startXenditCheckout(args);
 assert.equal(await h.adapter.recoverXenditOrderPayment(actor,order),"updated");
 assert.equal(h.http.filter(x=>x.options.method==="POST").length,1);
 assert.equal(h.http.at(-2).url,"https://api.xendit.co/v3/payment_requests/"+requestId);
 assert.equal(h.http.at(-1).url,"https://api.xendit.co/v3/payments/"+paymentId);
 assert.equal((await h.callback()).status,200);
 assert.equal(h.writes().length,2);
 assert.deepEqual(JSON.parse(JSON.stringify(h.writes()[0].params)),JSON.parse(JSON.stringify(h.writes()[1].params)));
});
test("recovery never calls provider for another customer, unknown or unbound purchase, or recorded purchase",async()=>{
 const h=harness();
 assert.equal(await h.adapter.recoverXenditOrderPayment(actor,order),"unavailable");assert.equal(h.http.length,0);
 await h.adapter.startXenditCheckout(args);h.denyOwner();
 assert.equal(await h.adapter.recoverXenditOrderPayment(actor,order),"unavailable");assert.equal(h.http.length,1);assert.equal(h.writes().length,0);
 const k=harness();await k.adapter.startXenditCheckout(args);k.state("paid");
 assert.equal(await k.adapter.recoverXenditOrderPayment(actor,order),"updated");assert.equal(k.http.length,1);assert.equal(k.writes().length,0);
});
test("recovery distinguishes provider pending, ended and unknown states without a ledger write",async()=>{
 for(const state of ["REQUIRES_ACTION","PENDING","ACCEPTING_PAYMENTS","AUTHORIZED","FAILED","EXPIRED","CANCELED","UNKNOWN"]){
  const h=harness();await h.adapter.startXenditCheckout(args);h.request.status=state;
  assert.equal(await h.adapter.recoverXenditOrderPayment(actor,order),["REQUIRES_ACTION","PENDING","ACCEPTING_PAYMENTS","AUTHORIZED"].includes(state)?"pending":["FAILED","EXPIRED","CANCELED"].includes(state)?"ended":"unavailable");
  assert.equal(h.http.length,2);assert.equal(h.writes().length,0);
 }
});
test("recovery rejects mismatched request fields, missing payment ID, mismatched capture, or changed binding",async()=>{
 for(const patch of [{reference_id:"other"},{payment_request_id:"other"},{type:"PAY_AND_SAVE"},{currency:"USD"},{request_amount:201},{latest_payment_id:null},{channel_code:"CARDS"}]){
  const h=harness();await h.adapter.startXenditCheckout(args);Object.assign(h.request,patch);
  assert.equal(await h.adapter.recoverXenditOrderPayment(actor,order),"unavailable");assert.equal(h.writes().length,0);
 }
 const h=harness();await h.adapter.startXenditCheckout(args);h.match(false);
 assert.equal(await h.adapter.recoverXenditOrderPayment(actor,order),"unavailable");assert.equal(h.writes().length,0);
 const k=harness();await k.adapter.startXenditCheckout(args);k.snapshotAmount(99);
 assert.equal(await k.adapter.recoverXenditOrderPayment(actor,order),"unavailable");assert.equal(k.http.length,1);assert.equal(k.writes().length,0);
});

test("expired order uses the same authoritative late-payment writer",async()=>{const h=harness();await h.adapter.startXenditCheckout(args);h.state("expired");assert.equal(await h.adapter.recoverXenditOrderPayment(actor,order),"updated");assert.equal(h.writes().length,1);assert.equal(h.http.filter(x=>x.options.method==="POST").length,1);});
