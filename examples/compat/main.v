module main

import expo
import os

fn main() {
	vm := expo.client(os.join_path(@VMODROOT, 'bin', 'ibex-v'))!
	source := 'function price(): number { return [2, 5].reduce((sum, n) => sum + n, 0) * 6; }'
	program := vm.compile(source)!
	report := vm.execute(program, expo.Config{ call: 'price' })!
	if !report.ok {
		eprintln(report.diagnostic())
		exit(report.exit_code)
	}
	println(report.result or { 'undefined' })
}
