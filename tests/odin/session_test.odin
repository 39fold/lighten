package lighten_tests

import E "../../src/engine"
import "core:fmt"
import "core:mem"
import "core:strings"
import "core:testing"

transition :: proc(s: ^E.Session, action: string, now: f64 = 0, signature: Maybe(string) = nil) -> E.Session_Result {
	r, err := E.session_transition(s^, action, now, "Fictional A", true, "", false, signature, s.generation)
	assert(err == "", err)
	s^ = r.session
	return r
}

finish_view :: proc(s: ^E.Session, signature: string, retained := true, generation := -1) {
	r, err := E.session_transition(s^, "finish", 0, signature = signature,
		generation = s.generation if generation == -1 else generation, retained = retained)
	assert(err == "", err)
	s^ = r.session
}
@(test) session_explicit_start_and_stability :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	s := E.session_new()
	testing.expect(t, !transition(&s, "observe", 0, "a").accept)
	_, err := E.session_transition(s, "start", 0, "A", false)
	testing.expect(t, err != "")
	transition(&s, "start")
	testing.expect(t, !transition(&s, "observe", 0, "a").accept)
	testing.expect(t, !transition(&s, "observe", 500, "a").accept)
	testing.expect(t, transition(&s, "observe", 1000, "a").accept)
	transition(&s, "submit", 1000, "a")
	transition(&s, "begin")
	transition(&s, "finish", 1000, "a")
	testing.expect(t, !transition(&s, "observe", 1500, "a").accept)
}
@(test) session_queue_bounds_and_pause_drain :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	s := E.session_new()
	transition(&s, "start")
	transition(&s, "submit")
	transition(&s, "begin")
	transition(&s, "submit")
	transition(&s, "submit")
	testing.expect_value(t, s.pending, 2)
	r := transition(&s, "submit")
	testing.expect(t, !r.accept)
	testing.expect_value(t, s.mode, "reading")
	testing.expect_value(t, r.events[0].kind, "gap")
	testing.expect_value(t, len(transition(&s, "submit").events), 0)
	transition(&s, "pause")
	_, err := E.session_transition(s, "resume", 0)
	testing.expect(t, err != "")
	transition(&s, "finish")
	testing.expect(t, transition(&s, "begin").accept)
	transition(&s, "finish")
	testing.expect(t, transition(&s, "begin").accept)
	transition(&s, "finish")
	testing.expect_value(t, s.mode, "paused")
	testing.expect_value(t, s.pending, 0)
	transition(&s, "resume")
	testing.expect_value(t, s.mode, "reading")
}
@(test) session_user_pause_keeps_accepted_work :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	s := E.session_new()
	transition(&s, "start")
	transition(&s, "submit")
	transition(&s, "begin")
	transition(&s, "submit")
	transition(&s, "pause")
	_, err := E.session_transition(s, "submit", 0)
	testing.expect(t, err != "")
	testing.expect(t, !transition(&s, "observe", 0, "z").accept)
	transition(&s, "finish")
	testing.expect(t, transition(&s, "begin").accept)
	transition(&s, "finish")
	testing.expect_value(t, s.mode, "paused")
}
@(test) session_stop_invalidates_and_requests_abort :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	s := E.session_new()
	transition(&s, "start")
	transition(&s, "submit")
	transition(&s, "begin")
	transition(&s, "submit")
	generation := s.generation
	result := transition(&s, "stop")
	testing.expect(t, result.abort)
	testing.expect_value(t, s.pending, 0)
	testing.expect(t, s.generation != generation)
	testing.expect_value(t, result.events[0].kind, "gap")
	_, err := E.session_transition(s, "start", 0, "B", true)
	testing.expect(t, err != "")
	transition(&s, "finish")
	transition(&s, "start")
	stale, stale_err := E.session_transition(s, "failure", 0, reason = "Old failure", generation = generation)
	testing.expect_value(t, stale_err, "")
	testing.expect_value(t, stale.session.mode, "reading")
}
@(test) session_delay_and_overload_do_not_accept :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	s := E.session_new()
	transition(&s, "start")
	transition(&s, "observe", 0, "a")
	r := transition(&s, "observe", 3000, "a")
	testing.expect(t, !r.accept)
	testing.expect_value(t, s.mode, "paused")
	testing.expect_value(t, r.events[0].kind, "gap")
	transition(&s, "resume")
	transition(&s, "submit")
	transition(&s, "begin")
	transition(&s, "submit")
	transition(&s, "submit")
	transition(&s, "observe", 0, "b")
	r = transition(&s, "observe", 1000, "b")
	testing.expect(t, !r.accept)
	testing.expect_value(t, s.mode, "reading")
	testing.expect_value(t, len(r.events), 1)
}

@(test) session_reads_moving_views_and_recovers_from_backlog :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	s := E.session_new()
	transition(&s, "start")
	for time in ([]f64{0, 500, 1000, 1500, 2000, 2500}) {
		// The view changes on every observation, so none settles for one second.
		r := transition(&s, "observe", time, "a" if int(time)%1000 == 0 else "b")
		testing.expect(t, !r.accept)
	}
	testing.expect(t, transition(&s, "observe", 3000, "c").accept)
	transition(&s, "submit", 3000, "c")
	transition(&s, "begin", 3000)
	transition(&s, "submit", 3500, "d")
	transition(&s, "submit", 4000, "e")
	transition(&s, "observe", 4000, "f")
	r := transition(&s, "observe", 5000, "f")
	testing.expect(t, !r.accept)
	testing.expect_value(t, s.mode, "reading")
	testing.expect_value(t, s.pending, 2)
	testing.expect_value(t, len(r.events), 1)
	testing.expect_value(t, len(transition(&s, "observe", 5500, "f").events), 0)
	transition(&s, "finish", 5500, "c")
	transition(&s, "begin", 5500)
	testing.expect(t, transition(&s, "observe", 6000, "latest").accept)
	transition(&s, "submit", 6000, "latest")
	testing.expect(t, !s.backlog && s.reason == "")
	testing.expect(t, !transition(&s, "observe", 6500, "latest").accept)
}
@(test) session_revisits_pending_views_do_not_queue_ocr :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	s := E.session_new()
	transition(&s, "start")
	transition(&s, "submit", 0, "a")
	transition(&s, "begin", 0)
	transition(&s, "submit", 500, "b")
	transition(&s, "observe", 1000, "a")
	testing.expect(t, !transition(&s, "observe", 2000, "a").accept,
		"Returning to a view already being read must not request another screenshot.")
	testing.expect(t, !transition(&s, "submit", 2000, "a").accept,
		"A repeated signature must not enter the queue twice.")
	testing.expect_value(t, s.pending, 1)
	testing.expect_value(t, s.viewStatus, "pending")
	transition(&s, "observe", 2000, "b")
	testing.expect_value(t, s.viewStatus, "pending")
	transition(&s, "submit", 2000, "c")
	r := transition(&s, "observe", 2500, "a")
	testing.expect(t, !r.accept && len(r.events) == 0 && !s.backlog,
		"A duplicate view must not report a new coverage gap when the queue is full.")
}

@(test) session_revisits_retained_views_survive_pause_but_not_new_documents :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	s := E.session_new()
	transition(&s, "start")
	for signature in ([]string{"a", "b"}) {
		testing.expect(t, transition(&s, "submit", 0, signature).accept)
		transition(&s, "begin")
		finish_view(&s, signature)
	}
	// Unlike lastSubmitted, completed history remembers A after B was read.
	transition(&s, "observe", 0, "a")
	testing.expect(t, !transition(&s, "observe", 1000, "a").accept)
	testing.expect_value(t, s.viewStatus, "read")
	transition(&s, "pause")
	transition(&s, "resume", 1000)
	testing.expect(t, !transition(&s, "observe", 2000, "a").accept)
	testing.expect_value(t, s.viewStatus, "read")
	// A changed number/negation must be read even if all other pixels match.
	transition(&s, "observe", 2000, "a-changed-one-pixel")
	testing.expect(t, transition(&s, "observe", 3000, "a-changed-one-pixel").accept)
	transition(&s, "stop")
	transition(&s, "start")
	transition(&s, "observe", 0, "a")
	testing.expect(t, transition(&s, "observe", 1000, "a").accept,
		"Even identical views must be read under a newly confirmed document.")
}

@(test) session_unretained_and_cancelled_reads_do_not_poison_history :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	s := E.session_new()
	transition(&s, "start")
	transition(&s, "submit", 0, "blank-or-failed")
	transition(&s, "begin")
	finish_view(&s, "blank-or-failed", false)
	testing.expect_value(t, len(s.activeSignatures), 0)
	testing.expect_value(t, len(s.completedSignatures), 0)
	transition(&s, "submit", 0, "other")
	transition(&s, "begin")
	finish_view(&s, "other")
	transition(&s, "observe", 0, "blank-or-failed")
	testing.expect(t, transition(&s, "observe", 1000, "blank-or-failed").accept)
	transition(&s, "submit", 1000, "blank-or-failed")
	transition(&s, "begin")
	finish_view(&s, "blank-or-failed", false)
	// Cached content needs no job; returning from it must still allow retrying a failure.
	testing.expect(t, !transition(&s, "observe", 1500, "other").accept)
	transition(&s, "observe", 2000, "blank-or-failed")
	testing.expect(t, transition(&s, "observe", 3000, "blank-or-failed").accept,
		"An unsuccessful read must be retryable after a visit to cached content.")
	transition(&s, "submit", 1000, "cancelled")
	transition(&s, "begin")
	old_generation := s.generation
	transition(&s, "submit", 1000, "queued")
	transition(&s, "stop")
	finish_view(&s, "cancelled", true, old_generation)
	testing.expect_value(t, len(s.activeSignatures), 0)
	testing.expect_value(t, len(s.completedSignatures), 0)
	transition(&s, "start")
	testing.expect(t, transition(&s, "submit", 0, "cancelled").accept)
	testing.expect(t, transition(&s, "submit", 0, "queued").accept)
}

@(test) session_view_history_is_bounded_and_updates_are_immutable :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	s := E.session_new()
	transition(&s, "start")
	for i in 0..<E.MAX_CAPTURES+1 {
		signature := fmt.aprintf("view-%d", i)
		transition(&s, "submit", 0, signature)
		transition(&s, "begin")
		before := s
		finish_view(&s, signature)
		testing.expect_value(t, len(before.activeSignatures), 1)
		testing.expect_value(t, before.activeSignatures[0], signature)
		testing.expect_value(t, len(s.activeSignatures), 0)
		testing.expect(t, len(s.completedSignatures) <= E.MAX_CAPTURES)
	}
	testing.expect_value(t, len(s.completedSignatures), E.MAX_CAPTURES)
	testing.expect(t, transition(&s, "submit", 0, "view-0").accept,
		"Eviction may cause a safe reread, never suppress unread content.")
	testing.expect(t, !transition(&s, "submit", 0, "view-1").accept)
}

@(test) session_errors_after_pause_are_recorded :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	s := E.session_new()
	transition(&s, "start")
	transition(&s, "submit")
	transition(&s, "begin")
	transition(&s, "pause")
	r, err := E.session_transition(s, "failure", 0, reason = "OCR failed after pause", generation = s.generation)
	testing.expect_value(t, err, "")
	testing.expect_value(t, r.events[0].kind, "gap")
	testing.expect(t, strings.contains(r.session.reason, "OCR failed after pause"))
}
@(test) session_cannot_rebind_active_or_paused :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	s := E.session_new()
	transition(&s, "start")
	_, err := E.session_transition(s, "start", 0, "Other", true)
	testing.expect(t, err != "")
	transition(&s, "pause")
	_, err = E.session_transition(s, "start", 0, "Other", true)
	testing.expect(t, err != "")
}
@(test) session_event_persistence_failure_pauses :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	s := E.session_new()
	transition(&s, "start")
	transition(&s, "event_failure")
	testing.expect_value(t, s.mode, "paused")
	testing.expect(t, strings.contains(s.reason, "could not be saved"))
	_, err := E.session_transition(s, "submit", 0)
	testing.expect(t, err != "")
}
