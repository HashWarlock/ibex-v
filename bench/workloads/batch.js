// The harness prepends policy.js to the batch.
let sum = 0;
for (let i = 0; i < 500; i++) {
  sum += quote();
}
console.log(sum);
