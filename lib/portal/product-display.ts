/** Presentation only: do not alter stored product names, SKUs, order references or evidence. */
export function displayProductName(title:string){
 return title.replace(/\s*\[SCHOOL DEMO\]\s*$/i,"").trim();
}
export function isSimulatedSku(sku:string){return sku.startsWith("school-demo/");}
