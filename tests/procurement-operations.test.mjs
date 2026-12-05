import {test} from "node:test";
import assert from "node:assert/strict";
import {uuid,integer,price,manila,actions} from "../lib/portal/procurement-operations.ts";
test("exact IDs and revisions",()=>{assert.equal(uuid("12345678-1234-1234-1234-123456789abc"),"12345678-1234-1234-1234-123456789abc");assert.equal(uuid("bad"),null);assert.equal(integer("0",0,10),0);assert.equal(integer("1.5",0,10),null);assert.equal(integer("11",0,10),null)});
test("money uses integer centavos",()=>{assert.equal(price("25.15"),2515);assert.equal(price("0",true),0);for(const v of ["0","1.001","-1","1e3","1000001"])assert.equal(price(v),null)});
test("Manila local date exact",()=>{assert.equal(manila("2026-12-05T21:00"),"2026-12-05T21:00+08:00");for(const v of ["2026-02-30T12:00","2026-12-05T24:00","2026-12-05T21:00Z"])assert.equal(manila(v),null)});
test("state and stock restrict offered decisions",()=>{assert.deepEqual(actions("ready",0),[]);assert.deepEqual(actions("ready",1),["publish"]);assert.deepEqual(actions("live",0),["pause","withdraw"]);assert.deepEqual(actions("paused",0),["withdraw"]);for(const s of ["withdrawn","expired","superseded","scheduled","unknown"])assert.deepEqual(actions(s,5),[])});
