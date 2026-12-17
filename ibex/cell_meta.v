module ibex

// Ordinary records, arrays and function objects usually have no custom
// descriptors, symbols or private fields. Allocate this metadata on the first
// write only. The shared empty instance is exclusively a read fallback.
@[heap]
struct CellMeta {
mut:
	descriptors   map[string]PropertyFlags
	private_slots map[u64]Value
	symbol_slots  map[u64]Value
	symbol_keys   map[u64]Value
}

const empty_meta = &CellMeta{}

@[inline]
fn (cell &Cell) meta() &CellMeta {
	if isnil(cell.extra) { return empty_meta }
	return cell.extra
}

fn (mut cell Cell) ensure_meta() &CellMeta {
	if isnil(cell.extra) { cell.extra = &CellMeta{} }
	return cell.extra
}

fn copy_cell_meta(data &CellMeta) &CellMeta {
	if isnil(data) { return unsafe { nil } }
	return &CellMeta{
		descriptors:   data.descriptors.clone()
		symbol_slots:  data.symbol_slots.clone()
		symbol_keys:   data.symbol_keys.clone()
		private_slots: data.private_slots.clone()
	}
}

fn (cell &Cell) copy_meta() &CellMeta {
	return copy_cell_meta(cell.extra)
}
