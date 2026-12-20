package lighten_tests

import E "../../src/engine"
import "core:mem"
import "core:strings"
import "core:testing"

@(test)
scope_preserves_out_of_window_history_and_streams :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	s := E.Scope {
		"2023-08-01",
		"2023-09-01",
		{{"Later operation", "2025-04-29", false}, {"Valve", "2023-08-17", true}},
	}
	r, err := E.scope_case(fresh(&env), s)
	testing.expect_value(t, err, "")
	testing.expect_value(t, r.procedureDate, "2023-08-17")
	for stream in ([]string{"Letter", "Ward"}) {
		c := capture()
		c.documentId, _ = E.stream_document(stream, "Note")
		c.documentDate = "2019-08-21"
		r = add(r, &env, c)
		if stream == "Letter" {
			state := E.workflow_new(r)
			state.selected = "2.03"
			editor := E.workflow_view(r, state).editor
			testing.expect(t, editor.decision.value == "" && len(editor.proposals) == 1)
			testing.expect(t, editor.candidates[0].outside)
		}
	}
	reopened, problem := E.restore_json(E.encode(r), dictionary(), &env)
	testing.expect_value(t, problem, "")
	view := E.scope_view(reopened)
	testing.expect(t, strings.contains(view.coverage, "Letters 1 · Ward notes 1"))
	testing.expect(t, len(view.timeline) == 2 && strings.contains(view.timeline[0], "target"))
	testing.expect(t, len(view.views) == 2 && strings.contains(view.views[0].label, "outside"))
	s.end = "2023-08-15"
	_, err = E.scope_case(fresh(&env), s)
	testing.expect(t, err != "")
	s.end = ""
	s.procedures[0].target = true
	_, err = E.scope_case(fresh(&env), s)
	testing.expect(t, err != "")
}
