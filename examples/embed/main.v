module main

import ibex
import os

// This callback is the only host function the script can call.
fn fee(args []ibex.Value) !ibex.Value {
	if args.len != 1 || args[0].kind != .number {
		return error('Expected a unit count')
	}
	return ibex.num(if args[0].n < 3 { 5.0 } else { 0.0 })
}

fn main() {
	source := os.read_file('examples/embed/rules.ts') or { panic(err) }
	program := ibex.compile(source, 'rules.ts') or { panic(err) }
	receipts := ibex.array_value([])
	inventory := ibex.object({
		'available': ibex.num(10)
		'price':     ibex.num(12)
		'receipts':  receipts
	})
	host := ibex.Host{
		globals:   {
			'inventory': inventory
		}
		functions: {
			'fee': fee
		}
	}
	mut session := ibex.open_session(program, ibex.Config{ fuel: 5000, allow_console: false }, host) or { panic(err) }
	before := session.checkpoint()
	quote := session.call('reserve', [ibex.num(2)])
	if !quote.report.ok { panic(quote.report.error) }
	println('Quote: ${quote.value}. Available after reservation: ${inventory.field('available')}')
	session.restore(before) or { panic(err) }
	println('After rollback: ${inventory.field('available')} available, receipts [${receipts}]')
	order := session.call('reserve', [ibex.num(3)])
	if !order.report.ok { panic(order.report.error) }
	println('Order: ${order.value}. Available: ${inventory.field('available')}. Receipts [${receipts}]')
}
