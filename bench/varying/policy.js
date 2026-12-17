// Reprice a proposed quantity change without committing it to the basket.
const basket = [
  { unit: 1200, units: 2 },
  { unit: 650, units: 3 },
  { unit: 425, units: 1 }
];

function quote(line, quantity, express) {
  const changed = basket[line];
  const previous = changed.units;
  changed.units = quantity;
  let total = 0;
  for (let i = 0; i < basket.length; i++) {
    const row = basket[i];
    const price = row.unit * row.units;
    total += row.units >= 3 ? Math.round(price * 9 / 10) : price;
  }
  changed.units = previous;
  return total + (express ? 950 : total < 5000 ? 500 : 0);
}

// Queried outside the timed region.
function basketState() {
  return basket[0].units * 100 + basket[1].units * 10 + basket[2].units;
}
