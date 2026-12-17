// A typed policy that can run directly or be packaged as VIB bytecode.
interface Route {
  name: string;
  minutes: number;
  open: boolean;
}

const routes: Route[] = [
  { name: "Harbor", minutes: 18, open: true },
  { name: "Ridge", minutes: 12, open: false },
  { name: "Pines", minutes: 15, open: true }
];

function choose(options: Route[]): Route {
  const candidates = options.filter(route => route.open);
  if (candidates.length === 0) throw "No routes are open";
  return candidates.reduce((best, next) => next.minutes < best.minutes ? next : best);
}

const route = choose(routes);
console.log(`Take ${route.name} (${route.minutes} min)`);
route.minutes;
