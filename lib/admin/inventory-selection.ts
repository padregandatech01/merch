import {questions,type Measure,type Selection} from "./stock-matrix";
export type Query = Record<string, string | string[] | undefined>;
function page(value: Query[string]) {
  return typeof value === "string" && /^[1-9]\d{0,6}$/.test(value) ? Number(value) : 1;
}

export function readSelection(q: Query): Selection {
  const candidateDay = typeof q.day === "string" && /^\d{4}-\d{2}-\d{2}$/.test(q.day) ? q.day : "";
  const timestamp = candidateDay ? Date.parse(candidateDay+"T00:00:00Z") : NaN;
  const day = Number.isFinite(timestamp) && new Date(timestamp).toISOString().slice(0,10)===candidateDay ? candidateDay : "";
  const measure = typeof q.measure === "string" && Object.hasOwn(questions,q.measure)
    ? q.measure as Measure : "available";
  const selection: Selection = {
    day, measure, rows:q.rows==="warehouse" ? "warehouse" : "sku",
    sku:typeof q.sku==="string" ? q.sku.slice(0,160) : "",
    warehouse:typeof q.warehouse==="string" ? q.warehouse.slice(0,160) : "",
    rowPage:page(q.rowPage), colPage:page(q.colPage),
  };
  return selection;
}
