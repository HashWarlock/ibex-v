// inventory and fee are supplied by the V host.
export function reserve(units: number): number {
  if (units > inventory.available) throw "Not enough stock";
  inventory.available -= units;
  const total = units * inventory.price + fee(units);
  inventory.receipts.push(total);
  return total;
}
