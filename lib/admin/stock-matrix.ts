export const questions = {
  available: ["What can we sell?", "Available to sell"],
  reserved: ["What is reserved?", "Reserved stock"],
  quarantined: ["What is quarantined?", "Quarantined stock"],
  on_hand: ["What is on hand?", "Physical stock on hand"],
  value: ["What is our stock worth?", "Inventory carrying value"],
} as const;
export type Measure = keyof typeof questions;
export type Axis = "sku" | "warehouse";
export type Cell = {sku: string; warehouse: string; value: string | null} & Record<Exclude<Measure,"value">, number>;
export type Snapshot = {day: string | null; skus: string[] | null; warehouses: string[] | null; rows: Cell[] | null};
export type Selection = {day: string; sku: string; warehouse: string; measure: Measure; rows: Axis; rowPage: number; colPage: number};

export function stockMatrix(cells: Cell[], measure: Measure, rows: Axis) {
  const column = rows === "sku" ? "warehouse" : "sku";
  const matrix = new Map<string,Map<string,Cell>>();
  const columnSet = new Set<string>();
  let total = BigInt(0);
  let complete = cells.length > 0;
  for (const cell of cells) {
    const value = cell[measure];
    if (value === null) complete = false;
    else total += BigInt(value);
    const values = matrix.get(cell[rows]) ?? new Map<string,Cell>();
    values.set(cell[column],cell);
    matrix.set(cell[rows],values);
    columnSet.add(cell[column]);
  }
  const rowKeys = [...matrix.keys()].sort();
  const columnKeys = [...columnSet].sort();
  return {matrix, total, complete, rowKeys, columnKeys};
}
