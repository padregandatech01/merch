import "server-only";
import {payMongoCheckoutReady,startPayMongoCheckout} from "./paymongo";
import {xenditCheckoutReady,startXenditCheckout} from "./xendit";
export function selectedPaymentProvider(){
 const p=process.env.CHECKOUT_PROVIDER??"paymongo";
 return p==="paymongo"||p==="xendit"?p:null;
}
export function checkoutReady(){
 const p=selectedPaymentProvider();
 return p==="xendit"?xenditCheckoutReady():p==="paymongo"?payMongoCheckoutReady():false;
}
export async function startCheckout(args:Parameters<typeof startPayMongoCheckout>[0]){
 const p=selectedPaymentProvider();
 if(p==="xendit")return startXenditCheckout(args);
 if(p==="paymongo")return startPayMongoCheckout(args);
 throw Error("Checkout unavailable");
}
