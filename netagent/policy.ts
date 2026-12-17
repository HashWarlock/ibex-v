// Embedded Ibex policy. Arguments contain evidence and allowed protocol names,
// never executable commands, connector handles or user-provided source code.
interface Evidence {
  intent: string;
  quality: number;
  prior: number;
  blocked: string;
  choices: string[];
  accepted: number;
  reviews: number;
}

interface Policy {
  denied: string[];
  minProbability: number;
  minMargin: number;
  unknownWeight: number;
}

function decide(rows: Evidence[], policy: Policy, requested: string, ambiguous: boolean) {
  const scores = [];
  let total = 0;
  let bestQuality = 0;
  let winner = -1;
  let best = 0;
  let second = 0;
  let rejection = "";
  for (let i = 0; i < rows.length; i++) {
    const row = rows[i];
    let reason = row.blocked;
    let protocol = "";
    if (policy.denied.includes(row.intent)) reason = "intent_denied";
    if (!reason) {
      if (requested === "auto") protocol = row.choices[0];
      else if (row.choices.includes(requested)) protocol = requested;
      else reason = "unsupported_protocol";
    }
    if (i === 0) rejection = reason;
    else if (rejection !== reason) rejection = "no_eligible_target";
    const weight = reason ? 0 : row.prior * row.quality;
    if (weight > 0 && row.quality > bestQuality) bestQuality = row.quality;
    if (weight > best) {
      second = best;
      best = weight;
      winner = i;
    } else if (weight > second) {
      second = weight;
    }
    total += weight;
    scores.push({ probability: weight, protocol: protocol, reason: reason });
  }
  // Keep uncertainty even for a single eligible target. Abbreviations add mass
  // to the hypothesis that the request meant something outside the registry.
  const unknown = policy.unknownWeight + (1 - bestQuality);
  total += unknown;
  for (let i = 0; i < scores.length; i++) {
    scores[i].probability = scores[i].probability / total;
  }
  // Smooth the confidence of one viable interpretation against independently
  // reviewed outcomes. A four-observation prior is centered on the base score.
  // Feedback may withhold a read. It cannot resolve ambiguity or enable a gate.
  const raw = best / total;
  let probability = raw;
  let residual = unknown / total;
  if (winner >= 0 && second === 0 && !ambiguous && rows[winner].reviews > 0) {
    const row = rows[winner];
    probability = (4 * raw + row.accepted) / (4 + row.reviews);
    scores[winner].probability = probability;
    residual = 1 - probability;
  }
  const runnerUp = second > unknown ? second : unknown;
  const lead = second === 0 ? probability - residual : (best - runnerUp) / total;
  const margin = lead > 0 ? lead : 0;
  let decision = "clarify";
  let reason = "low_probability";
  if (winner < 0) {
    decision = "deny";
    reason = rejection;
  } else if (ambiguous) {
    reason = "ambiguous_command";
  } else if (second > 0) {
    reason = "ambiguous_target";
  } else if (raw >= policy.minProbability && probability >= policy.minProbability) {
    if (margin >= policy.minMargin && (best - runnerUp) / total >= policy.minMargin) {
      decision = "translate";
      reason = "accepted";
    } else {
      reason = "low_margin";
    }
  }
  return { decision: decision, reason: reason, index: winner, probability: probability,
           margin: margin, raw_probability: raw, unknown_probability: residual, rows: scores };
}
