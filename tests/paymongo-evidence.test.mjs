import {createHmac} from "node:crypto";
import assert from "node:assert/strict";
import {test} from "node:test";
import {checkSignature,checkoutUrl,paidCheckout} from "../lib/payments/paymongo-evidence.ts";

const now=Date.now();
const timestamp=String(Math.floor(now/1000));
const orderId="572a9fd4-617c-4a64-8dd6-8c5ed2168ca0";
const checkout={id:"cs_checkout",type:"checkout_session",attributes:{
  reference_number:orderId,payments:[{id:"pay_attempt",attributes:{status:"failed"}},
    {id:"pay_confirmed",attributes:{status:"paid",currency:"PHP",amount:20000,paid_at:Number(timestamp)}}]
}};
const event={type:"checkout_session.payment.paid",livemode:true,data:checkout};
const raw=JSON.stringify({data:{id:"evt_capture",type:"event",attributes:event}});
const secret="isolated-signature-test";
const signed=(body,t=timestamp)=>createHmac("sha256",secret).update(t+"."+body).digest("hex");

test("checks the raw webhook body, active mode and timestamp",()=>{
  const header="t="+timestamp+",te=,li="+signed(raw);
  assert.equal(checkSignature(raw,header,secret,true,now),true);
  assert.equal(checkSignature(raw+" ",header,secret,true,now),false);
  assert.equal(checkSignature(raw,header,secret,false,now),false);
  assert.equal(checkSignature(raw,header,secret,true,now+301000),false);
  assert.equal(checkSignature(raw,header+",t="+timestamp,secret,true,now),false);
});
test("requires exactly one paid charge attached to a checkout and stable order",()=>{
  const data=paidCheckout(JSON.parse(raw),true);
  assert.equal(data.orderId,orderId);
  assert.equal(data.chargeId,"pay_confirmed");
  assert.equal(data.amount,20000);
  assert.equal(paidCheckout({data:{...event,livemode:false}},true),null);
  assert.equal(paidCheckout({data:{...event,data:{...checkout,attributes:{...checkout.attributes,payments:[...checkout.attributes.payments,...checkout.attributes.payments]}}}},true),null);
  assert.equal(paidCheckout({data:event},true).ref,"cs_checkout:pay_confirmed");
});
test("accepts only the provider's hosted origin",()=>{
  assert.equal(checkoutUrl("https://checkout.paymongo.com/next"),"https://checkout.paymongo.com/next");
  for(const value of ["https://checkout.paymongo.com.evil.invalid/id","https://user@checkout.paymongo.com/id","http://checkout.paymongo.com/id","https://checkout.paymongo.com/"]){
    assert.equal(checkoutUrl(value),null);
  }
});
