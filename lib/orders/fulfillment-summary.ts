export type FulfillmentSummary={ordered:number;dispatched:number;delivered:number;cancelled:number;failed:number;returned:number};
export function fulfillmentLabel(state:string,f?:FulfillmentSummary):string|null {
 if(state!=="paid")return null;
 if(!f||Object.values(f).some(n=>!Number.isSafeInteger(n)||n<0)||f.ordered<=0||f.dispatched+f.cancelled>f.ordered||f.delivered>f.dispatched||f.returned>f.delivered||f.failed>f.dispatched)return "Fulfillment status unavailable";
 if(f.returned>0)return "Return recorded";
 if(f.failed>0)return "Delivery issue recorded";
 if(f.cancelled===f.ordered)return "All units cancelled";
 if(f.delivered+f.cancelled===f.ordered)return f.cancelled?"Delivery complete · some units cancelled":"Delivered";
 if(f.delivered>0)return "Partially delivered";
 if(f.dispatched>0)return "Dispatched · awaiting delivery";
 return "To dispatch";
}
