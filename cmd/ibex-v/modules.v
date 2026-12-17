module main

import crypto.sha256
import encoding.utf8
import ibex
import os

// Imports are a capability of trusted CLI source files only. The bytecode,
// inline, stdin, embedding and MCP paths never receive a filesystem resolver.
struct LocalModules {
	root  string
	cache bool
mut:
	files    []ibex.ModuleFile
	edges    []map[string]int
	heights  []int
	indices  map[string]int
	bytes    int
	tokens   int
	requests int
	hashes   []string
}

fn (g &LocalModules) resolve_file(from string, spec string) !string {
	if !spec.starts_with('./') && !spec.starts_with('../') {
		return error('expected relative module path')
	}
	ext := os.file_ext(spec)
	if ext !in ['', '.ts', '.js'] {
		return error('${from}: only .ts or .js imports are supported: ${spec}')
	}
	base := os.dir(from) + os.path_separator + spec
	suffixes := if ext == '' { ['.ts', '.js'] } else { [''] }
	for suffix in suffixes {
		path := base + suffix
		info := os.stat(path) or { continue }
		canonical := os.real_path(path)
		if !canonical.starts_with(g.root) || os.file_ext(canonical) !in ['.ts', '.js']
			|| '..' in canonical.split(os.path_separator) {
			return error('${from}: module outside entry directory or invalid target: ${spec}')
		}
		if info.get_mode().typ != .regular {
			return error('${from}: expected regular module file: ${spec}')
		}
		if info.size > max_input { return error('${from}: module exceeds 16 MiB: ${spec}') }
		return canonical
	}
	return error('${from}: module not found: ${spec}')
}

fn (mut g LocalModules) visit(file ibex.ModuleFile, source string, depth int) !int {
	path := file.filename
	g.indices[path] = -1
	g.bytes += source.len
	g.tokens += file.token_count
	g.requests += file.requests.len
	if g.bytes > max_input || g.tokens > 500_000 || g.requests > 1024 {
		return error('${path}: module graph exceeds 16 MiB, 500000 tokens or 1024 requests')
	}
	mut edges := map[string]int{}
	mut targets := []string{}
	mut height := 1
	for spec in file.requests {
		resolved := g.resolve_file(path, spec)!
		mut index := g.indices[resolved] or { -2 }
		if index == -1 { return error('${path}: cyclic import of ${spec}') }
		if index == -2 {
			if depth >= 16 || g.indices.len >= 64 {
				return error('${path}: module depth or file limit exceeded')
			}
			text := read_input(resolved)!.bytestr()
			if text.len > max_input - g.bytes {
				return error('${path}: module graph exceeds 16 MiB')
			}
			if !utf8.validate_str(text) { return error('${resolved}: expected UTF-8 source') }
			child := ibex.parse_module(text, resolved)!
			index = g.visit(child, text, depth + 1)!
		}
		// A previously visited dependency can complete a longer path than
		// the first traversal, even if the DFS call stack itself stays short.
		if depth + g.heights[index] > 16 {
			return error('${path}: module depth or file limit exceeded')
		}
		if height <= g.heights[index] { height = g.heights[index] + 1 }
		edges[spec] = index
		if g.cache { targets << index.str() }
	}
	index := g.files.len
	g.indices[path] = index
	g.files << file
	g.edges << edges
	g.heights << height
	// Bind both the file bytes and the resolved dependency edges, including
	// deduplication through symlinks, to the disk cache key.
	if g.cache {
		g.hashes << sha256.hexhash(path) + sha256.hexhash(source) + '[' + targets.join(',') + ']'
	}
	return index
}

fn local_module_program(directory string, source string, filename string) !ibex.Program {
	path := os.real_path(filename)
	entry := ibex.parse_module(source, path)!
	if !entry.link { return cached_program(directory, source, filename) }
	root := os.real_path(os.dir(os.abs_path(filename))).trim_right(os.path_separator) + os.path_separator
	if !path.starts_with(root) { return error('${filename}: module entry outside its directory') }
	mut graph := LocalModules{ root: root, cache: directory != '' }
	graph.visit(entry, source, 1)!
	if directory == '' { return ibex.link_modules(graph.files, graph.edges, filename) }
	dir := cache_dir(directory)!
	// A non-UTF8 namespace cannot collide with a valid single-file source.
	key := cache_key('\xffmodules-v1:' + graph.hashes.join('|'), filename)!
	slot := cache_slot(dir, key)
	if hit := cache_read(slot, key, filename) { return hit }
	program := ibex.link_modules(graph.files, graph.edges, filename)!
	cache_write(slot, key, ibex.encode(program)!)!
	return program
}
