module ibex

pub enum Op {
	number
	text
	yes
	no
	nil_value
	undefined
	lookup
	store
	bind
	constant
	enter
	leave
	dup
	dup2
	drop
	swap
	get
	set
	array_new
	object_new
	closure
	call
	unary
	binary
	jump
	jump_false
	jump_true
	result
	ret
	raise
	get_method
	call_method
	try_begin
	try_end
	try_finally
	yield_value
}

pub struct Instruction {
pub mut:
	op   Op
	a    int
	s    string
	line int
}

pub struct Function {
pub mut:
	name   string
	params []string
	code   []Instruction
}

pub struct Program {
pub mut:
	source    string
	functions []Function
}
