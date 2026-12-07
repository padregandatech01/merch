import test from "node:test";import assert from "node:assert/strict";import {csv,csvCell} from "../lib/export-csv.ts";
test("CSV preserves missing and numeric zero separately",()=>{assert.equal(csv([[null,0,"zero"]]),',"0","zero"\r\n');assert.equal(csvCell(undefined),"");});
test("text formulas are neutralized; quoting and multiline text preserved",()=>{assert.equal(csvCell("=1+1"),'"\'=1+1"');assert.equal(csvCell("  @A1"),'"\'  @A1"');assert.equal(csvCell(-2),'"-2"');assert.equal(csvCell('a"b,c\n'),'"a""b,c\n"');});
