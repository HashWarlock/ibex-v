// Export one small, reviewable, offline subgraph. The Hashstack CLI checks
// that its SQLite index is current before every get and neighbors operation.
import {execFileSync} from 'node:child_process';
import {existsSync, readFileSync, renameSync, writeFileSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {join} from 'node:path';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';

const root = fileURLToPath(new URL('..', import.meta.url));
const cli = process.env.HASHSTACK_BIN || 'hashstack';
const anchor = 'document:docs/network-memory/inventory.json';
const out = join(root, 'examples/network/vendors/memory.json');
const check = process.argv[2] === '--check';
assert.ok(process.argv.length === (check ? 3 : 2), 'Usage: node tools/network-memory.mjs [--check]');
function graph(command, key) {
  return JSON.parse(execFileSync(cli,[command,key],{cwd:root,encoding:'utf8',maxBuffer:4*1024*1024}));
}
const inventory = graph('get',anchor);
const outgoing = () => graph('neighbors',anchor).filter(e=>e.direction==='out' && e.relation==='references');
const links = outgoing();
assert.ok(links.some(e=>e.node.id==='component:Network agent'),'Missing agent link');
const nodes = links.filter(e=>e.node.kind==='document').map(e=>{
  assert.ok(e.node.id.startsWith('document:docs/network-memory/'));
  const node = graph('get',e.node.hash);
  assert.equal(node.id,e.node.id,'Graph changed during export');
  assert.equal(node.hash,e.node.hash);
  return node;
});
// A child edit (such as a revoked write grant) need not change the root.
const identities = edges => edges.map(({node})=>[node.id,node.hash]);
assert.deepEqual(identities(outgoing()),identities(links),'A profile or review changed during export');
assert.equal(graph('get',anchor).hash,inventory.hash,'Inventory changed during export');
const output = JSON.stringify({schema:1,inventory,nodes},null,2)+'\n';
assert.ok(Buffer.byteLength(output)<=1048576,'Network memory exceeds 1 MiB');
if (check) {
  assert.ok(existsSync(out) && readFileSync(out,'utf8')===output,'Refresh the network snapshot with mise run net-memory');
} else {
  const tmp = out+'.'+process.pid+'.tmp';
  writeFileSync(tmp,output,{flag:'wx',mode:0o600});
  renameSync(tmp,out);
}
console.log((check?'Verified':'Exported')+' '+(1+nodes.length)+' Hashstack documents · sha256:'+createHash('sha256').update(output).digest('hex'));
