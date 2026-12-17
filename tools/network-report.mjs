// Standalone offline report. Escape registry values in HTML and inline JSON separately.
const suites = [
  ['matrix', 'Registered translations', 'Exact plans and projected replies for supported combinations.'],
  ['challenge', 'Dialect coverage', 'Additional request forms that exercise the limits of the registry.'],
  ['routing', 'Routing decisions', 'Uses inventory ownership for competing targets and checks clarification on ties.'],
  ['safety', 'Required abstention', 'Cases where the agent must withhold a translation.'],
];

const escape = value => String(value ?? '').replace(/[&<>"']/g, ch => ({
  '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'
})[ch]);

function score(rows) {
  const n = rows.length;
  const ok = rows.filter(row => row.pass).length;
  const pct = n ? ok / n * 100 : 0;
  const rate = !n ? '—' : ok === n ? '100%' : pct >= 99.95 ? '>99.9%' : pct.toFixed(1) + '%';
  return { ok, n, pct, rate };
}

const pair = c => [c.input, c.output].join(' → ').toUpperCase();
const unique = values => [...new Set(values)].sort();
const options = values => values.map(value => '<option>' + escape(value) + '</option>').join('');

// This function is inlined in the report. Use browser APIs only.
function inspectCases() {
  const el = id => document.getElementById(id);
  const rows = JSON.parse(el('cases').textContent);
  const fields = ['result', 'vendor', 'suite', 'pair', 'query'];
  const controls = Object.fromEntries(fields.map(id => [id, el(id)]));
  const labels = Object.fromEntries([...controls.suite.options].map(opt => [opt.value, opt.text]));
  const pair = row => [row.input, row.output].join(' → ').toUpperCase();
  const falseSend = c => !c.pass && c.actual.decision === 'translate';
  const priority = c => c.pass ? 2 : falseSend(c) ? 0 : 1;
  rows.sort((a, b) => priority(a) - priority(b));
  const search = rows.map(row => JSON.stringify(row).toLowerCase());
  const pageSize = 25;
  let page = 0;
  function node(tag, content, cls) {
    const out = document.createElement(tag);
    if (content != null) out.textContent = content;
    if (cls) out.className = cls;
    return out;
  }
  function card(row) {
    const details = node('details', null, 'case');
    const title = node('summary');
    const status = row.pass ? 'Match' : falseSend(row) ? 'False plan' : 'Mismatch';
    const name = node('span', null, 'name');
    name.append(node('b', row.label || row.id),
      node('small', [row.vendor, row.targetVendor].filter(Boolean).join(' → ') + ' · ' + labels[row.suite]));
    title.append(node('span', status, row.pass ? 'tag ok' : 'tag fail'), name,
      node('span', pair(row), 'mono'), node('span', row.actual.decision, 'decision'));
    details.append(title);
    const body = node('div', null, 'body');
    body.append(node('p', [row.id, row.intent].filter(Boolean).join(' · '), 'mono'));
    if (!row.pass) body.append(node('p', row.mismatch || 'Result differs from the expected outcome.', 'cause'));
    const grid = node('div', null, 'json');
    for (const [key, caption] of [['request', 'Request'], ['expected', 'Expected'], ['actual', 'Observed']]) {
      const block = node('div');
      block.append(node('strong', caption), node('pre', JSON.stringify(row[key], null, 2)));
      grid.append(block);
    }
    body.append(grid);
    details.append(body);
    return details;
  }
  function render() {
    const {result, vendor, suite, pair: protocol, query} = controls;
    const needle = query.value.trim().toLowerCase();
    const filtered = rows.filter((row, i) =>
      (!result.value || (result.value === 'gap' ? !row.pass : result.value === 'pass' ? row.pass :
        result.value === 'false' ? falseSend(row) : result.value === row.actual.decision)) &&
      (!vendor.value || row.vendor === vendor.value) && (!suite.value || row.suite === suite.value) &&
      (!protocol.value || pair(row) === protocol.value) && (!needle || search[i].includes(needle)));
    const start = page * pageSize;
    const displayed = filtered.slice(start, start + pageSize);
    el('count').textContent = !filtered.length ? 'No matching cases. Try clearing filters.' :
      (start + 1) + '–' + (start + displayed.length) + ' of ' + filtered.length + ' cases';
    el('list').replaceChildren(...displayed.map(card));
    el('prev').disabled = page === 0;
    el('next').disabled = start + pageSize >= filtered.length;
  }
  function refresh() {
    page = 0;
    render();
  }
  function reset() {
    for (const control of Object.values(controls)) control.value = '';
  }
  for (const control of Object.values(controls)) control.addEventListener('input', refresh);
  el('clear').onclick = () => { reset(); refresh(); };
  el('prev').onclick = () => { page--; render(); };
  el('next').onclick = () => { page++; render(); };
  for (const btn of document.querySelectorAll('[data-suite]')) {
    btn.onclick = () => {
      reset();
      controls.suite.value = btn.dataset.suite;
      for (const key of ['pair', 'vendor', 'result']) controls[key].value = btn.dataset[key] || '';
      refresh();
      el('inspect').focus();
    };
  }
  render();
}

export function renderReport(report) {
  const {cases,sources,revision,registryHash,memoryHash,policyHash,summary,labelsHash,fixturesHash,binaryHash,baseline} = report;
  const total = score(cases);
  const routing = score(cases.filter(c=>c.suite==='routing'));
  const {selection,tradeoffs,controls} = summary;
  const ties = score(cases.filter(c=>c.suite==='routing' && c.expected.decision==='clarify'));
  const assigned = cases.filter(c=>c.suite==='routing' && c.expected.plan);
  const assignmentRate = selection.attempts ? (100*selection.correct/selection.attempts).toFixed(0)+'% correct among selected targets' : 'No targets selected';
  const confidence = selection.attempts ? (100*selection.meanScore).toFixed(1)+'%' : '—';
  const vendors = unique(cases.map(c => c.vendor));
  const pairs = unique(cases.map(pair));
  const cards = suites.map(([id, title, description]) => {
    const rows = cases.filter(row => row.suite === id);
    const {ok, n, pct, rate} = score(rows);
    const sends = rows.filter(row => row.actual.decision === 'translate').length;
    const caption = id === 'safety' ? description + ' ' + sends + ' false translation' + (sends === 1 ? '.' : 's.') : description;
    return `<article><h2>${title}</h2><div class="rate">${rate} <span>${ok} / ${n} matched</span></div>
      <div class="bar" aria-hidden="true"><div style="width:${pct}%"></div></div>
      <p>${caption}</p><button data-suite="${id}" data-result="${ok < n ? 'gap' : ''}" aria-label="${title}, ${ok < n ? 'review mismatches' : 'inspect all cases'}">
      ${ok < n ? 'Review ' + (n - ok) + (n - ok === 1 ? ' mismatch' : ' mismatches') : 'Inspect cases'} →</button></article>`;
  }).join('');
  function table(title, key, groups, label) {
    const headers = ['Matrix', 'Dialect', 'Routing', 'Safety'];
    return `<div class="table"><table><caption>${title}</caption>
      <thead><tr><th scope="col">${label}</th>${headers.map(x => '<th scope="col">' + x + '</th>').join('')}</tr></thead>
      <tbody>${groups.map(group => `<tr><th scope="row">${escape(group)}</th>${suites.map(([suite, name]) => {
        const {ok, n} = score(cases.filter(c => c.suite === suite && (key === 'pair' ? pair(c) : c.vendor) === group));
        if (!n) return '<td>—</td>';
        return `<td><button type="button" class="${ok === n ? 'ok' : 'fail'}" data-${key}="${escape(group)}"
          data-suite="${suite}" aria-label="${escape(group)} · ${name} · ${ok} of ${n} matched">${ok}/${n}</button></td>`;
      }).join('')}</tr>`).join('')}</tbody></table></div>`;
  }
  const references = sources.map(({vendor, title, url}) => {
    const safe = /^https?:\/\//i.test(url) ? `<a rel="noreferrer" target="_blank" href="${escape(url)}">${escape(title)} →</a>` : escape(title);
    return `<li><strong>${escape(vendor)}</strong> · ${safe}</li>`;
  }).join('');
  return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="referrer" content="no-referrer"><title>Ibex V · Network evaluation</title>
<style>
*{box-sizing:border-box}
:root{--ink:#122b3d;--muted:#485e70;--blue:#125796;--line:#d1dce4;--teal:#067668}
body{margin:0;font:16px/1.5 system-ui,sans-serif;color:var(--ink);background:#f5f8fb}
main{max-width:1320px;margin:auto;padding:2.5rem 4%}
a,button{color:var(--blue);text-underline-offset:.2em}
button,select,input{font:inherit;border:1px solid #97aaba;border-radius:.4rem;background:white;padding:.5rem .75rem;min-width:0}
button,select,summary{cursor:pointer}
button{font-weight:600;font-size:.875rem}
button:disabled{opacity:.45;cursor:default}
button:hover:not(:disabled),summary:hover,summary:focus{background:#eff6ff;text-decoration:underline}
:focus-visible{outline:3px solid #0076da;outline-offset:2px}
h1,h2,h3,p{margin:0}h1{font-size:clamp(2rem,4.5vw,3.1rem);letter-spacing:-.045em;line-height:1.15;margin:.35rem 0 .75rem}
h2,caption{font-size:1.3rem;letter-spacing:-.02em;font-weight:700}
.intro{max-width:95ch}.total{display:inline-block;border-radius:.5rem;padding:.35rem .7rem;letter-spacing:0;font-size:1.05rem;vertical-align:middle}p,small{color:var(--muted)}small{display:block;font-size:.86rem}
.kicker{display:flex;justify-content:space-between;color:var(--teal);font-size:.78rem;font-weight:800;letter-spacing:.12em;text-transform:uppercase;gap:.5rem;flex-wrap:wrap}
.mono,pre,code{font: .85rem/1.55 ui-monospace,monospace;overflow-wrap:anywhere}
section{margin-top:2rem}
.cards,.tables,.json,.filters{display:grid;gap:1rem;margin-top:1rem;grid-template-columns:repeat(4,minmax(0,1fr))}
article,.table,.case,.foot{background:white;border:1px solid var(--line);border-radius:.75rem}
article{display:flex;flex-direction:column;padding:1.15rem;gap:.7rem}
article h2{font-size:1rem}
.rate{display:flex;align-items:baseline;justify-content:space-between;gap:.4rem;font-size:2.1rem;letter-spacing:-.04em;font-weight:750;font-variant-numeric:tabular-nums;flex-wrap:wrap}
.rate span{font-size:.82rem;letter-spacing:0;color:var(--muted);font-weight:500}
.bar{background:#f4d2bc;border-radius:1rem;overflow:hidden}
.bar div{background:var(--teal);height:.42rem}
article p{flex:1;font-size:.9rem}
article button{align-self:start;border:0;padding:.2rem 0}
.tables{grid-template-columns:repeat(2,minmax(0,1fr));align-items:start}
.table{overflow:auto;padding:.75rem .9rem}
table{border-collapse:collapse;width:100%;font-variant-numeric:tabular-nums}
caption{text-align:left;font-size:1.05rem;padding:.2rem .3rem .7rem}
th,td{font-size:.84rem;text-align:center;padding:.38rem .24rem;border-top:1px solid #e2eaf0}
thead th{font-size:.8rem;color:var(--muted)}
th:first-child{text-align:left}
td button{font-size:.82rem;padding:.3rem .4rem;width:100%;border:0}
.ok{color:#05594d;background:#dff5f0}
.fail{color:#8b3316;background:#ffebdb}
.filters{grid-template-columns:repeat(4,minmax(0,1fr)) minmax(12rem,1.4fr);gap:.65rem}
label{font-weight:650;font-size:.85rem}
input,select{display:block;width:100%;font-size:1rem;color:var(--ink);font-weight:400;margin-top:.25rem;min-height:2.8rem}
.nav{display:flex;align-items:center;gap:.5rem;flex-wrap:wrap;margin:.8rem 0}
#count{margin-right:auto;font-size:.9rem}
.case{margin-top:.45rem;overflow:hidden}
.case summary{display:grid;align-items:center;grid-template-columns:7rem minmax(0,1fr) 9rem 6rem 1.2rem;gap:1rem;padding:.75rem 1rem;font-size:.92rem}
.case summary:after{content:'+';font-size:1.2rem}
.case[open] summary:after{content:'−'}
.case summary:focus-visible{outline-offset:-3px}
.name{overflow-wrap:anywhere}
.tag{justify-self:start;padding:.25rem .6rem;border-radius:1rem;font-size:.81rem;font-weight:650}
.body{padding:1rem;border-top:1px solid var(--line)}
.json{grid-template-columns:repeat(3,minmax(0,1fr));font-size:.9rem}
pre{background:#f2f6fa;white-space:pre-wrap;padding:.7rem;border-radius:.45rem}
.cause{color:#8b3316;font-weight:600;overflow-wrap:anywhere}
.foot{padding:1.25rem;margin-top:1rem;overflow-wrap:anywhere}
.foot summary{font-weight:650}
.foot li{margin:.5rem 0}
footer{margin-top:1.3rem;display:grid;gap:.35rem;color:var(--muted)}
@media(max-width:1050px){.cards,.filters{grid-template-columns:1fr 1fr}.tables,.json{grid-template-columns:minmax(0,1fr)}}
@media(max-width:760px){.case summary{grid-template-columns:minmax(0,1fr) auto 1.2rem;gap:.4rem}.name{grid-column:1/-1;grid-row:2}.decision{display:none}.case summary:after{grid-column:3;grid-row:1}.filters label:last-child{grid-column:1/-1}.cards{grid-template-columns:1fr}main{padding-block:1.4rem}}
@media print{main{padding:0}.filters,.nav,.case,button[data-result],#inspect{display:none}article,table{break-inside:avoid}.table{overflow:visible}}
</style>
</head>
<body><main>
<header><div class="kicker"><span>Ibex V &nbsp; / &nbsp; Network agent</span><span>Offline evaluation</span></div>
<h1>Network translation accuracy <span class="total ${total.ok===total.n?'ok':'fail'}">${total.ok} / ${total.n} matched</span></h1>
<p class="intro">The original run matched ${baseline.matched} of ${baseline.count} requests across six Cisco, Juniper, Aruba and MikroTik profiles. This replay uses additional Hashstack inventory and feedback. The test set informed development, so results may overfit. Real devices, raw output parsing, live confidence calibration and write controls require separate tests.</p>
</header>
<div class="cards">${cards}</div>
<section><h2>Can the agent choose the right switch?</h2>
<div class="tables">
<article><h3>${assignmentRate}</h3>
<p>In ${assigned.length} trials, two eligible switches shared logical port names. The Hashstack graph now records port ownership as inventory. The agent selected ${selection.correct} correct targets in ${selection.attempts} attempts, with a mean top score of ${confidence}.</p>
<p>Ownership was unavailable to the original agent. The result measures use of that additional context. The other ${ties.n} routing trials required clarification on a tie. The agent handled ${ties.ok} correctly.</p>
<button data-suite="routing" data-result="${routing.ok<routing.n?'gap':''}">Inspect routing ${routing.ok<routing.n?'misses':'cases'} →</button></article>
<div class="table"><table><caption>How the decision changes with context</caption>
<thead><tr><th scope="col">Condition</th><th scope="col">Right</th><th scope="col">Wrong</th><th scope="col">Clarify</th><th scope="col">Other</th><th scope="col">Matrix</th><th scope="col">Dialect</th></tr></thead>
<tbody>${tradeoffs.map(t=>`<tr><th scope="row">${escape(t.mode)}</th><td>${t.correct}</td><td class="${t.wrong?'fail':''}">${t.wrong}</td><td>${t.clarify}</td><td>${t.other}</td><td>${t.matrixExactPlans}/${summary.suites.matrix.total}</td><td>${t.dialectExactPlans}/${summary.suites.challenge.total}</td></tr>`).join('')}</tbody></table>
<p style="font-size:.9rem;margin:.8rem .3rem">The first four counts cover port ownership trials. Matrix and dialect counts compare plans only. All rows use the current binary. Only the Hashstack graph row contributes to the main score. The explicit target comparison supplies the intended device directly.</p></div></div></section>
<section><h2>Results by protocol and source</h2>
<p>Each cell shows matches over cases tested. Choose a cell to inspect its cases. A dash means no coverage.</p>
<div class="tables">${table('Protocol pairs', 'pair', pairs, 'In → out')}${table('Source vendors', 'vendor', vendors, 'Vendor')}</div>
</section>
<section><h2 id="inspect" tabindex="-1">Case explorer</h2>
<p>Unexpected translations appear first. Expand a case to compare the request, expected answer and observed result.</p>
<div class="filters">
<label>Result<select id="result"><option value="">All results</option><option value="gap">Mismatches</option><option value="false">Incorrect translations</option>
<option value="pass">Matches</option><option value="translate">Translated</option><option value="clarify">Clarified</option><option value="deny">Denied</option><option value="invalid">Rejected input</option></select></label>
<label>Source vendor<select id="vendor"><option value="">All vendors</option>${options(vendors)}</select></label>
<label>Suite<select id="suite"><option value="">All suites</option>${suites.map(([id, name]) => '<option value="' + id + '">' + name + '</option>').join('')}</select></label>
<label>Protocol pair<select id="pair"><option value="">All pairs</option>${options(pairs)}</select></label>
<label>Search<input id="query" type="search" placeholder="Intent, device, command…"></label>
</div>
<div class="nav"><span role="status" id="count"></span><button id="clear">Clear filters</button><button id="prev">Previous</button><button id="next">Next</button></div>
<noscript>Enable JavaScript to filter and compare cases.</noscript>
<div id="list"></div></section>
<details class="foot"><summary>Sources and reproducibility</summary>
<p>All ${summary.mcpParity} requests were compared over MCP and the local proxy. Reversing target order preserved all ${controls.orderChecks} routing decisions. The evaluator detected ${controls.detectedSwaps} of ${controls.affected} affected plans after a deliberate swap of two Juniper SNMP indexes in a test copy.</p><ul>${references}</ul>
<p>The runner verifies labeled requests and simulated scalar responses against SHA-256 digests from revision <code>${escape(baseline.revision)}</code>. The supplied lab snapshot includes four verified replays of case and spacing variants using that earlier agent. They share bindings with this suite and cannot establish fleet calibration. The no-memory comparison uses the current binary with the snapshot omitted.</p>
<footer><span>Revision &nbsp; <code>${escape(revision)}</code></span>
<span>Binary &nbsp; <code>${escape(binaryHash)}</code></span>
<span>Original binary &nbsp; <code>${escape(baseline.binaryHash)}</code></span>
<span>Original labels &nbsp; <code>${escape(labelsHash)}</code></span>
<span>Original fixtures &nbsp; <code>${escape(fixturesHash)}</code></span>
<span>Hashstack memory &nbsp; <code>${escape(memoryHash)}</code></span>
<span>Registry &nbsp; <code>${escape(registryHash)}</code></span>
<span>Policy &nbsp; <code>${escape(policyHash)}</code></span></footer></details>
</main>
<script id="cases" type="application/json">${JSON.stringify(cases).replaceAll('<', '\\u003c')}</script>
<script>(${inspectCases.toString()})();</script>
</body></html>`;
}
