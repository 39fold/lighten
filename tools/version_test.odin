package main

import "core:mem"
import "core:testing"

@(test) product_versions_require_a_normalized_numeric_triplet :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	for version in ([]string{"0.0.0", "1.2.3", "10.20.30"}) {testing.expect(t, valid_project_version(version))}
	for version in ([]string{"", "1", "1.2", "1.2.3.4", "v1.2.3", "01.2.3", "1.02.3", "1.2.03", "-1.2.3", "1.2.x", "1.2.3-dev", "1.2.3\n", "1.2.3/other"}) {
		testing.expect(t, !valid_project_version(version))
	}
}

@(test) snapshot_names_derive_from_the_supplied_version :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	testing.expect_value(t, snapshot_branch("1.2.3"), "snapshot/lighten-1.2.3")
	testing.expect_value(t, snapshot_branch("2.0.1"), "snapshot/lighten-2.0.1")
	version := project_version()
	testing.expect(t, valid_project_version(version))
}
