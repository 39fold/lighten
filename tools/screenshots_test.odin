package main

import "core:mem"
import "core:testing"

@(test) screenshot_png_header_checks_dimensions_and_budget :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	width, height, ok := png_dimensions(read("tests/fixtures/clinic-2018.png"))
	testing.expect(t, ok)
	testing.expect_value(t, width, 1203)
	testing.expect_value(t, height, 1700)
	for invalid in ([]string{"", "not PNG", "\x89PNG\r\n\x1a\n"}) {
		_, _, valid := png_dimensions(invalid)
		testing.expect(t, !valid)
	}
	header := make([]u8, 24)
	copy(header, transmute([]u8)read("tests/fixtures/clinic-2018.png")[:24])
	// 1400 x 1500 is exactly the crop budget. These are header-only tests,
	// not assertions that arbitrary PNG chunks decode successfully.
	copy(header[16:24], []u8{0, 0, 5, 120, 0, 0, 5, 220})
	_, _, boundary_ok := png_dimensions(string(header))
	testing.expect(t, boundary_ok)
	header[23] += 1
	_, _, oversized := png_dimensions(string(header))
	testing.expect(t, !oversized)
	copy(header[16:24], []u8{0, 0, 0, 0, 0, 0, 0, 1})
	_, _, zero := png_dimensions(string(header))
	testing.expect(t, !zero)
	copy(header[16:24], []u8{255, 255, 255, 255, 255, 255, 255, 255})
	_, _, huge := png_dimensions(string(header))
	testing.expect(t, !huge)
}
