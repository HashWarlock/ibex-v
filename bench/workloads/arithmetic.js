let state = 7;
for (let i = 0; i < 25000; i++) {
  state = (state * 31 + i) % 1000003;
}
console.log(state);
