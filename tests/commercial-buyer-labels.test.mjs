import assert from "node:assert/strict";
import test from "node:test";
import {labelWinners} from "../app/admin/reports/commercial/buyer-labels.ts";

test("first-place ties retain identical spend and link only to available buyer records",()=>{
  const winners=["known","unnamed","missing"].map(buyer=>({buyer,spend:"10000"}));
  const labels=labelWinners(winners,[{user_id:"known",display_name:"  Maria Cruz "},{user_id:"unnamed",display_name:" "}]);
  assert.deepEqual(labels,[
    {...winners[0],label:"Maria Cruz",href:"/admin/accounts/known"},
    {...winners[1],label:"Buyer unnamed",href:"/admin/accounts/unnamed"},
    {...winners[2],label:"Buyer missing",href:null}
  ]);
});
