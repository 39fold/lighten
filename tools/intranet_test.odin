package main

import E "../src/engine"
import "core:mem"
import "core:strings"
import "core:testing"

@(test)
intranet_keeps_four_exact_paths_and_one_fixed_origin :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	for invalid in ([]string{"", "http://lighten.test", "https://", "https://*.test", "https://user@site.test", "https://site.test/", "https://site.test:0", "https://site.test:65536", "https://site.test:443", "https://site..test", "https://site.test?q", "https://site.test#x", "https://site.test; connect-src *", "https://site.test\"\n"}) {
		testing.expect(t, !E.workspace_gateway(invalid), invalid)
	}
	template := read("src/template.html")
	host :: "https://lighten.example.org:8443"
	page, err := intranet_page(template, host)
	testing.expect_value(t, err, "")
	testing.expect(t, strings.contains(page, `data-intranet="https://lighten.example.org:8443"`))
	testing.expect(t, strings.contains(page, "connect-src https://lighten.example.org:8443/lighten-ai/api/status https://lighten.example.org:8443/lighten-ai/api/tags https://lighten.example.org:8443/lighten-ai/api/show https://lighten.example.org:8443/lighten-ai/api/chat;"))
	testing.expect(t, !strings.contains(page, "http://127.0.0.1:11434/api/"))
	_, err = intranet_page(page, host)
	testing.expect(t, err != "")
	_, err = intranet_page(replace(template, "/api/chat;", "/api/;"), host)
	testing.expect(t, err != "")
}
