// Prices are cents. Apply a 10% discount on 3+ of the same product.
// Charge $5 delivery below $50 after discounts.
const basket = [
  { unit: 1200, units: 2 },
  { unit: 650, units: 3 },
  { unit: 425, units: 1 }
];

function quote() {
  let total = 0;
  for (let i = 0; i < basket.length; i++) {
    const row = basket[i];
    const price = row.unit * row.units;
    total += row.units >= 3 ? price * 9 / 10 : price;
  }
  return total + (total < 5000 ? 500 : 0);
}
