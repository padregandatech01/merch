import assert from "node:assert/strict";
import test from "node:test";
import {stockMatrix} from "../lib/admin/stock-matrix.ts";

const balance = {sku:"TEST-SKU",warehouse:"TEST-WH",available:0,on_hand:4,reserved:3,quarantined:1,value:"9007199254740994"};
test("closing balances preserve genuine zero and distinguish missing scope",()=>{
  assert.equal(stockMatrix([], "available", "sku").complete,false);
  const reported = stockMatrix([balance], "available", "sku");
  assert.equal(reported.complete,true);
  assert.equal(reported.total,BigInt(0));
});
test("pivot preserves exact carrying value across the reviewed day",()=>{
  const cells=[balance,{...balance,sku:"TEST-OTHER",value:"18"}];
  for(const axis of ["warehouse","sku"]){
    const report=stockMatrix(cells,"value",axis);
    assert.equal(report.total,BigInt("9007199254741012"));
    assert.equal(report.complete,true);
  }
  const report=stockMatrix([...cells,{...balance,sku:"TEST-UNKNOWN",value:null}],"value","sku");
  assert.equal(report.complete,false);
  assert.equal(report.matrix.get("TEST-UNKNOWN").get("TEST-WH").value,null);
});
