import assert from "node:assert/strict";
import test from "node:test";
import { closedMonths, evaluate, coveredHistory } from "../lib/insights.ts";
const months=closedMonths(new Date("2026-11-30T16:00:00Z"));
const series=(values)=>months.map((month,i)=>({month,value:values[i]}));
test("Manila closed month boundary",()=>assert.deepEqual(months,["2026-06-01","2026-07-01","2026-08-01","2026-09-01","2026-10-01","2026-11-01"]));
test("missing history blocks prediction, not adjacent valid comparison",()=>{const r=evaluate(series([null,2,3,4,5,6]));assert.equal(r.forecast,null);assert.equal(r.change.delta,1);});
test("complete series compares rolling baseline with naive",()=>{const r=evaluate(series([0,0,0,3,6,9]));assert.equal(r.forecast.value,6);assert.ok(Math.abs(r.forecast.mae-14/3)<1e-10);assert.equal(r.forecast.naiveMae,3);assert.equal(r.forecast.beatsNaive,false);});
test("verified zero remains zero",()=>assert.equal(evaluate(series([0,0,0,0,0,0])).forecast.value,0));
test("nonconsecutive, malformed and invalid values block forecast",()=>{const r=series([1,2,3,4,5,6]);r[0].month="2026-06-02";assert.equal(evaluate(r).forecast,null);r[4].month="2026-08-01";assert.equal(evaluate(r).change,null);assert.equal(evaluate(series([1,2,3,4,-1,6])).forecast,null);});
test("coverage adapter rejects duplicates, withheld, missing and unsafe values",()=>{const r=coveredHistory(months,[{month:months[0],coverage:"verified",value:"0"},{month:months[1],coverage:"withheld",value:9},{month:months[2],coverage:"verified",value:1},{month:months[2],coverage:"verified",value:1},{month:months[3],coverage:"verified",value:"9007199254740992"}]);assert.deepEqual(r.map(x=>x.value),[0,null,null,null,null,null]);});

test("approved-history metadata remains unavailable after expiry, withdrawal and source change",()=>{const rows=["expired","withdrawn","source_changed","not_approved","withheld","scheduled"].map((status,i)=>({month:months[i],coverage:"unavailable",status,value:"10",revision:1}));const r=coveredHistory(months,rows);assert.deepEqual(r.map(x=>x.value),[null,null,null,null,null,null]);assert.deepEqual(r.map(x=>x.status),rows.map(x=>x.status));assert.equal(evaluate(r).forecast,null);});
test("verified-empty contradictions and negative values rejected",()=>{const r=coveredHistory(months,[{month:months[0],coverage:"verified",status:"verified_empty",value:"1"},{month:months[1],coverage:"verified",status:"verified_empty",value:"0"},{month:months[2],coverage:"verified",status:"expired",value:"10"},{month:months[3],coverage:"verified",status:"verified",value:"-1"}]);assert.deepEqual(r.map(x=>x.value),[null,0,null,null,null,null]);assert.equal(r[0].status,"invalid");assert.equal(r[1].status,"verified_empty");});

import {historyBars} from "../lib/insights.ts";
test("chart keeps zero distinct from unavailable",()=>assert.deepEqual(historyBars([{month:"2026-10-01",value:0},{month:"2026-11-01",value:null},{month:"2026-12-01",value:50},{month:"2027-01-01",value:-1}]).map(x=>x.percent),[0,null,100,null]));
