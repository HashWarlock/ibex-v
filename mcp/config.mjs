#!/usr/bin/env node
// Emit, never install, a client-specific absolute launch configuration.
import { join } from 'node:path';
const path = join(import.meta.dirname, 'server.mjs');
if (process.argv.includes('--codex')) {
  console.log('[mcp_servers.ibex_v]\ncommand = ' + JSON.stringify(process.execPath) +
    '\nargs = [' + JSON.stringify(path) + ']');
} else {
  console.log(JSON.stringify({ mcpServers: { ibex_v: {
    command: process.execPath, args: [path],
  } } }, null, 2));
}
