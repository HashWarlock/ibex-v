const line = '{"order":71,"items":[{"cost":32,"qty":2},{"cost":18,"qty":5},{"cost":40,"qty":1}]}';
let sum = 0;
for (let i = 0; i < 200; i++) {
  const order = JSON.parse(line);
  const prices = order.items.map(item => item.cost * item.qty);
  const total = prices.reduce((a, b) => a + b, 0);
  sum += JSON.stringify({ id: order.order, total: total }).length + total;
}
console.log(sum);
