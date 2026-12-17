module ibex

// Dense arrays and most objects have no index gaps. Allocate on the first
// missing index and drop the table when the last gap is filled. Collection
// iterators also use these indices for entries deleted during iteration.
@[heap]
struct CellHoles {
mut:
	slots map[int]bool
}

@[inline]
fn (c &Cell) is_hole(index int) bool {
	return !isnil(c.holes) && index in c.holes.slots
}

fn (mut c Cell) mark_hole(index int) {
	if isnil(c.holes) { c.holes = &CellHoles{} }
	c.holes.slots[index] = true
}

@[inline]
fn (mut c Cell) fill_hole(index int) {
	if isnil(c.holes) { return }
	c.holes.slots.delete(index)
	if c.holes.slots.len == 0 { c.holes = unsafe { nil } }
}

fn copy_holes(holes &CellHoles) &CellHoles {
	if isnil(holes) { return unsafe { nil } }
	return &CellHoles{ slots: holes.slots.clone() }
}
