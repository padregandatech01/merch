import test from "node:test";
import assert from "node:assert/strict";
import {portalMode,activePortalPath,customerItems,supplierItems} from "../lib/portal/navigation-model.ts";
test("supplier context requires a direct supplier or verified linked type and supplier route",()=>{
 assert.equal(portalMode("/portal",false,"publisher","manga"),"customer");
 assert.equal(portalMode("/portal/contracts",false,"publisher","manga"),"supplier");
 assert.equal(portalMode("/portal/contracts",false,null,"manga"),"customer");
 assert.equal(portalMode("/portal",true,null,"anime"),"supplier");
 assert.equal(portalMode("/portal/library",false,"publisher","manga"),"customer");
 assert.equal(portalMode("/portal/plan",false,"licensor","anime"),"customer");
 assert.equal(portalMode("/portal/checkout",false,"wholesaler","merch"),"customer");
 assert.equal(portalMode("/portal/read/chapter",false,null,"manga"),"immersive");
});
test("navigation highlights exact workspace not unrelated prefix",()=>{
 assert.equal(activePortalPath("/portal/orders","/portal","customer"),false);
 assert.equal(activePortalPath("/portal/books/edition","/portal","customer"),true);
 assert.equal(activePortalPath("/portal/order-support","/portal/orders","customer"),true);
 assert.equal(activePortalPath("/portal/checkout","/portal/bag?q=abc","customer"),true);
 assert.equal(activePortalPath("/portal","/portal/supplier/overview","supplier"),true);
 assert.equal(activePortalPath("/portal","/portal/supplier/overview","customer"),false);
});
test("customer and supplier menus preserve department-specific routes",()=>{
 assert.deepEqual(customerItems("anime").map(x=>x.href),["/portal","/portal/plan"]);
 assert.equal(customerItems("merch","art print","2")[1].href,"/portal/bag?q=art+print&page=2");
 assert.equal(supplierItems("manga","My titles").secondary.length,6);
 assert.equal(supplierItems("anime","My projects").primary.some(x=>x.href==="/portal/statements"),false);
});
