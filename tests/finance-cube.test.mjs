import test from "node:test";
import assert from "node:assert/strict";
import {cube,value,group} from "../lib/finance-cube.ts";
const months=["2026-06-01","2026-07-01"],part=(month,rows,status="released")=>({month,status,revision:1,through_time:"2026-08-01T00:00:00Z",rows});
const book=(id,format,n)=>({volume_id:id,format,label:id,units_delivered:String(n)});
test("edition format slice, dice and totals reconcile",()=>{
 const c=cube([part(months[0],[book("A","digital",3),book("A","print",2)]),part(months[1],[book("B","digital",4)])],months,"manga");
 assert.equal(value(c,"manga",months,"units_delivered"),"9");assert.equal(value(c,"manga",months,"units_delivered","","digital"),"7");assert.equal(value(c,"manga",months,"units_delivered","A","digital"),"3");
 assert.equal(value(c,"manga",months,"units_delivered","A"),"5");assert.equal(value(c,"manga",months,"units_delivered","B"),"4");
 assert.equal(group(months[0],"quarter"),"2026 Q2");assert.equal(group(months[1],"quarter"),"2026 Q3");
});
test("whole partition duplicate or invalid grain blocks even filtered value",()=>{
 const a=book("A","digital",3),b=book("B","print",4);
 for(const rows of [[a,b,b],[a,{...b,format:"unknown"}]])assert.equal(value(cube([part(months[0],rows)],months,"manga"),"manga",[months[0]],"units_delivered"),"Unavailable");
 assert.equal(value(cube([part(months[0],[a]),part(months[0],[a])],months,"manga"),"manga",[months[0]],"units_delivered"),"Unavailable");
});
test("missing or withdrawn history not zero, verified empty is zero",()=>{
 for(const status of ["expired","withdrawn","source_changed","not_approved","too_large"])assert.equal(value(cube([part(months[0],[],status)],months,"merch"),"merch",[months[0]],"sold_units"),"Unavailable");
 assert.equal(value(cube([part(months[0],[],"no_data")],months,"merch"),"merch",[months[0]],"sold_units"),"0");
 assert.equal(value(cube([part(months[0],[],"withheld")],months,"merch"),"merch",[months[0]],"sold_units"),"Withheld");
 assert.equal(value(cube([part(months[0],[{sku_id:"A",sold_units:"2"}],"no_data")],months,"merch"),"merch",[months[0]],"sold_units"),"Unavailable");
});
test("closing active accounts use last selected month, starts additive",()=>{
 const c=cube(months.map((m,i)=>part(m,[{offer_id:"P",month_end_active:String(10+i),paid_period_starts:"12"}])),months,"anime");
 assert.equal(value(c,"anime",[...months].reverse(),"month_end_active"),"11");
 assert.equal(value(c,"anime",months,"paid_period_starts"),"24");
});
test("exact signed centavos and missing costs",()=>{
 const c=cube([part(months[0],[{sku_id:"X",gross_margin_centavos:"-12345",matched_cogs_centavos:null,recognized_net_sales_centavos:"9007199254740993"}])],months,"merch");
 assert.equal(value(c,"merch",[months[0]],"gross_margin_centavos"),"−₱123.45");assert.equal(value(c,"merch",[months[0]],"matched_cogs_centavos"),"Unavailable");
 assert.equal(value(c,"merch",[months[0]],"recognized_net_sales_centavos"),"₱90,071,992,547,409.93");
});
test("unsafe number, repeated period or unapproved member rejected",()=>{
 const c=cube([part(months[0],[{sku_id:"X",sold_units:9007199254740992}])],months,"merch");
 assert.equal(value(c,"merch",[months[0]],"sold_units"),"Unavailable");assert.equal(value(c,"merch",[months[0],months[0]],"sold_units"),"Unavailable");assert.equal(value(c,"merch",[months[0]],"sold_units","unknown"),"Unavailable");
});