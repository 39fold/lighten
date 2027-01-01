package lighten_tests

import E "../../src/engine"
import "core:encoding/json"
import "core:mem"
import "core:strings"
import "core:testing"

@(test)
workspace_preserves_distinct_views_and_literal_search :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	c := capture("🚲 The licence is NOT\napproved. Cost [42].")
	c.documentId = "Council meeting"
	c.capturedAt = "2026-10-03T15:03:01Z"
	w, err := E.workspace_add(E.workspace_new(&env), c, &env)
	testing.expect_value(t, err, "")
	testing.expect_value(t, w.captures[0].created, c.capturedAt)
	c.documentId = "Different meeting"
	second: E.Workspace
	second, err = E.workspace_add(w, c, &env)
	testing.expect_value(t, err, "")
	testing.expect_value(t, len(w.captures), 1)
	testing.expect_value(t, len(second.captures), 2)
	testing.expect(t, second.captures[0].id != second.captures[1].id)
	hits := E.workspace_search(second, "not approved")
	testing.expect_value(t, len(hits), 2)
	testing.expect_value(t, hits[0].match, "NOT\napproved")
	testing.expect_value(t, len(E.workspace_search(second, "[42]")), 2)
	testing.expect_value(t, len(E.workspace_search(second, "[4.]")), 0)
	testing.expect_value(t, len(E.workspace_search(second, "council")), 1)
	amount := strings.concatenate({"opening ", strings.repeat("x", 110)})
	excerpt := E.workspace_excerpt(strings.concatenate({amount, " 4200.50 ", strings.repeat("more ", 50)}), {0, 7})
	testing.expect(t, strings.has_suffix(excerpt, "4200.50 …"))
	with_gap: E.Workspace
	with_gap, err = E.workspace_gap(second, "Meeting", "Fast scroll", &env)
	testing.expect_value(t, err, "")
	testing.expect(t, strings.contains(E.workspace_text(with_gap), "1 collection gaps"))
	reopened: E.Workspace
	reopened, err = E.workspace_decode(E.as_value(with_gap))
	testing.expect_value(t, err, "")
	testing.expect_value(t, E.workspace_check(reopened), "")
	testing.expect_value(t, E.workspace_snapshot(reopened), E.workspace_snapshot(with_gap))
	testing.expect(t, E.workspace_snapshot(reopened) != E.workspace_snapshot(second))
	prompt, issue := E.workspace_prompt(reopened, []string{reopened.captures[0].id}, "summary", "")
	testing.expect_value(t, issue, "")
	testing.expect(t, strings.contains(prompt, `"collectionGaps":1`) && !strings.contains(prompt, "Fast scroll"))
	_, err = E.workspace_decode(E.as_value(fresh(&env)))
	testing.expect(t, err != "")
}

@(test)
workspace_ai_requires_local_service_and_current_cited_sources :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	parse :: proc(s: string) -> json.Value {
		value, err := json.parse(s, .JSON)
		assert(err == .None)
		return value
	}
	tags := parse(`{"models":[{"name":"reader:latest","size":4000000000,"digest":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","details":{"format":"gguf"}}]}`)
	for status in ([]string{`{}`, `{"cloud":{"disabled":false}}`, `{"cloud":{"disabled":"true"}}`}) {
		_, problem := E.workspace_models(parse(status), tags)
		testing.expect(t, problem != "")
	}
	models, err := E.workspace_models(parse(`{"cloud":{"disabled":true}}`), tags)
	testing.expect_value(t, err, "")
	testing.expect_value(t, len(models), 1)
	details := parse(`{"details":{"format":"gguf"},"capabilities":["completion"],"model_info":{"reader.context_length":8192}}`)
	env := environment()
	w := E.workspace_new(&env)
	w, err = E.workspace_add(w, capture("New budget is 4200 pounds."), &env)
	testing.expect_value(t, err, "")
	w, err = E.workspace_add(w, capture("Private attachment"), &env)
	testing.expect_value(t, err, "")
	ids := []string{w.captures[0].id}
	for bad in ([][]string{nil, {"foreign"}, {ids[0], ids[0]}}) {
		_, problem := E.workspace_request(w, bad, "summary", "", models[0], details, 0, 0)
		testing.expect(t, problem != "")
	}
	_, err = E.workspace_request(w, ids, "question", "", models[0], details, 0, 0)
	testing.expect(t, err != "")
	_, err = E.workspace_request(w, ids, "key_points", "", models[0], details, 32768, 0)
	testing.expect(t, err != "")
	request: E.Workspace_Request
	request, err = E.workspace_request(w, ids, "question", "What is the budget?", models[0], details, 0, 0)
	testing.expect_value(t, err, "")
	wire := E.encode(request.body)
	testing.expect(t, strings.contains(wire, "4200") && !strings.contains(wire, "Private attachment") && !strings.contains(wire, "data:image"))
	result :: proc(id, quote: string) -> string {
		content := E.encode(struct {claims: []E.Workspace_Claim, limitations: string}{{{"Budget", {{id, quote}}}}, ""})
		return E.encode(struct {model, done_reason: string, done: bool, message: struct {role, content: string}}{"reader:latest", "stop", true, {"assistant", content}})
	}
	for bad in ([]string{result(ids[0], "4500"), result(w.captures[1].id, "Private attachment"), "{}", "invalid"}) {
		_, problem := E.workspace_receive(w, request, bad, &env)
		testing.expect(t, problem != "")
	}
	valid := result(ids[0], "4200 pounds")
	// Even a syntactically complete, correctly cited claim is unsafe on a length stop.
	for failure in ([]struct {from, to, expected: string}{
		{`"stop"`, `"length"`, "length limit"},
		{`"stop"`, `""`, "omitted the stop reason"},
		{`"stop"`, `"private"`, "unexpected stop reason"},
		{`"done":true`, `"done":false`, "did not finish"},
		{`"reader:latest"`, `"other:latest"`, "selected model"},
		{`"stop"`, `"stop","remote_host":"private"`, "remote model"},
		{`"stop"`, `"length","remote_model":"private"`, "remote model"},
		{`"stop"`, `"stop","remote_model":false`, "remote model"},
		{`"stop"`, `"stop","error":"private"`, "reported an error"},
	}) {
		reply, _ := strings.replace_all(valid, failure.from, failure.to)
		rejected, problem := E.workspace_receive(w, request, reply, &env)
		testing.expect(t, strings.contains(problem, failure.expected) && !strings.contains(problem, "private"))
		testing.expect_value(t, len(rejected.answers), 0)
	}
	answered: E.Workspace
	answered, err = E.workspace_receive(w, request, valid, &env)
	testing.expect_value(t, err, "")
	testing.expect_value(t, len(answered.answers), 1)
	testing.expect_value(t, len(w.answers), 0)
	testing.expect(t, !strings.contains(E.encode(answered), `"gateway"`))
	managed, issue := E.workspace_receive(w, request, valid, &env, "https://ai.example.test")
	testing.expect_value(t, issue, "")
	restored, restore_err := E.workspace_decode(E.as_value(managed))
	testing.expect_value(t, restore_err, "")
	testing.expect_value(t, restored.answers[0].gateway, "https://ai.example.test")
	managed.answers[0].gateway = "http://ai.example.test/api/chat"
	_, issue = E.workspace_decode(E.as_value(managed))
	testing.expect(t, issue != "")
	later: E.Workspace
	later, err = E.workspace_add(answered, capture("Revised budget is 4600 pounds."), &env)
	testing.expect_value(t, err, "")
	_, err = E.workspace_receive(later, request, valid, &env)
	testing.expect(t, err != "")
	testing.expect(t, later.answers[0].snapshot != E.workspace_snapshot(later))
	long: E.Workspace
	long, err = E.workspace_add(w, capture(strings.repeat("project ", 1200)), &env)
	testing.expect_value(t, err, "")
	_, err = E.workspace_request(long, []string{long.captures[2].id}, "summary", "", models[0], details, 0, 0)
	testing.expect(t, strings.contains(err, "budget"))
}

@(test)
workspace_reply_budget_keeps_sources_and_reserves_framing :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	w, err := E.workspace_add(E.workspace_new(&env), capture("End of the selected text."), &env)
	testing.expect_value(t, err, "")
	ids := []string{w.captures[0].id}
	model := E.Workspace_Model{name = "reader:latest", digest = strings.repeat("a", 64)}
	details, issue := json.parse(`{"details":{"format":"gguf"},"capabilities":["completion"],"model_info":{"test.context_length":16384}}`, .JSON)
	testing.expect(t, issue == .None)
	body, plan := E.workspace_request_body(w, ids, "summary", "", model, details, 0, 0)
	testing.expect_value(t, plan.issue, "")
	testing.expect_value(t, plan.contextSize, 16384)
	testing.expect(t, plan.replyTokens > 4096 && strings.contains(body, `"num_ctx":16384`))
	o := E.object(details)
	// The estimate reserves the widest context and reply fields on the wire.
	input := plan.contextSize - plan.replyTokens
	testing.expect(t, input >= len(body) + 1024)
	for available in ([]int{2048, 1024, 1023}) {
		o["template"] = strings.repeat("x", 16384 - input - available)
		wire, check := E.workspace_request_body(w, ids, "summary", "", model, o, 0, 0)
		if available < 1024 {
			testing.expect(t, wire == "" && check.replyTokens == 0 && strings.contains(check.issue, "budget"))
		} else {
			testing.expect_value(t, check.issue, "")
			testing.expect_value(t, check.replyTokens, available)
			testing.expect(t, strings.contains(wire, "End of the selected text."))
			testing.expect(t, len(wire) + len(E.value_string(o["template"])) + 1024 + available <= check.contextSize)
		}
	}
}

@(test)
workspace_auto_scales_without_overriding_manual_limits :: proc(t: ^testing.T) {
	testing.expect_value(t, E.workspace_budget(262144, 4096, 0, 0).replyLimit, 32768)
	testing.expect_value(t, E.workspace_budget(262144, 4096, 32768, 0).replyLimit, 28672)
	for item in ([]struct {limit, input, window, reply, expected_window, expected_reply: int}{
		{262144, 4096, 0, 0, 32768, 16384},
		{262144, 16384, 0, 0, 32768, 16384},
		{262144, 16385, 0, 0, 65536, 16384},
		{262144, 50000, 0, 0, 131072, 32768},
		{262144, 110000, 0, 0, 131072, 21072},
		{262144, 140000, 0, 0, 262144, 32768},
		{262144, 4096, 0, 32768, 65536, 32768},
		{262144, 4096, 262144, 16384, 262144, 16384},
		{262144, 30000, 32768, 0, 32768, 2768},
		{98304, 70000, 0, 0, 98304, 24576},
		{16384, 8192, 0, 0, 16384, 8192},
		{8192, 7168, 0, 0, 8192, 1024},
		{262144, 261120, 0, 0, 262144, 1024},
	}) {
		plan := E.workspace_budget(item.limit, item.input, item.window, item.reply)
		testing.expect_value(t, plan.issue, "")
		testing.expect_value(t, plan.contextSize, item.expected_window)
		testing.expect_value(t, plan.replyTokens, item.expected_reply)
		testing.expect(t, plan.contextSize <= item.limit && plan.replyTokens + item.input <= plan.contextSize)
		testing.expect(t, plan.waitSeconds >= 180 && plan.waitSeconds <= 1800)
	}
	for bad in ([]struct {input, window, reply: int}{
		{4096, -1, 0}, {4096, 8192, 0}, {4096, 0, 4096}, {4096, 0, -1},
		{4096, 131072, 0}, {4096, 32768, 32768}, {32769, 0, 32768}, {64513, 0, 0},
	}) {
		plan := E.workspace_budget(65536, bad.input, bad.window, bad.reply)
		testing.expect(t, plan.issue != "" && plan.contextSize == 0 && plan.replyTokens == 0)
	}
}

@(test)
workspace_uses_language_model_context_and_rejects_ambiguous_metadata :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	for item in ([]struct {info: string, expected: int}{
		{`{"general.architecture":"test","test.context_length":65536,"vision.context_length":262144}`, 65536},
		{`{"test.context_length":1048576}`, 262144},
		{`{"test.context_length":98304}`, 98304},
		{`{"general.architecture":"test","vision.context_length":262144}`, 0},
		{`{"test.context_length":32768,"other.context_length":65536}`, 0},
		{`{"test.context_length":32768.5}`, 0},
		{`{"test.context_length":4294967296}`, 0},
		{`{"test.context_length":"32768"}`, 0},
		{`{}`, 0},
	}) {
		details, err := json.parse(strings.concatenate({`{"details":{"format":"gguf"},"capabilities":["completion"],"model_info":`, item.info, "}"}), .JSON)
		testing.expect(t, err == .None)
		limit, problem := E.workspace_model_limit(details)
		testing.expect_value(t, limit, item.expected)
		testing.expect_value(t, problem == "", item.expected > 0)
	}
}

@(test)
workspace_controls_require_explicit_selection_consent_and_quiet_capture :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator

	disabled :: proc(host: E.Workspace_Host, id: string) -> bool {
		for control in E.workspace_controls(host) {
			if control.id == id {return control.disabled}
		}
		panic("Missing workspace control")
	}
	host := E.Workspace_Host{preview = true, region = true}
	testing.expect(t, !disabled(host, "collect-step") && disabled(host, "explore-step") && disabled(host, "ask-step"))
	host.hasViews = true
	testing.expect(t, !disabled(host, "explore-step") && !disabled(host, "ask-step") && disabled(host, "ask-selected"))
	testing.expect(t, disabled(host, "auto") && !disabled(host, "read"))
	testing.expect(t, disabled(host, "connect") && disabled(host, "prepare") && disabled(host, "run"))
	host.confirmed, host.selected = true, true
	testing.expect(t, !disabled(host, "auto") && !disabled(host, "prepare") && disabled(host, "run"))
	testing.expect(t, !disabled(host, "connect") && disabled(host, "model"))
	host.connected = true
	testing.expect(t, disabled(host, "connect") && disabled(host, "model") && disabled(host, "run"))
	host.authorised = true
	testing.expect(t, !disabled(host, "model"))
	testing.expect(t, !disabled(host, "run"))
	host.modelBlocked = true
	testing.expect(t, disabled(host, "run") && !disabled(host, "prepare"))
	host.modelBlocked, host.missingInput = false, true
	testing.expect(t, disabled(host, "run") && disabled(host, "prepare"))
	host.missingInput = false
	host.session.mode = "reading"
	testing.expect(t, disabled(host, "run") && disabled(host, "read") && !disabled(host, "pause"))
	host.session.mode, host.session.processing = "paused", true
	testing.expect(t, disabled(host, "resume") && disabled(host, "run") && disabled(host, "prepare"))
	host.session.processing, host.handoff = false, true
	testing.expect(t, disabled(host, "context") && disabled(host, "reply-limit"))
	testing.expect(t, disabled(host, "title") && disabled(host, "collect-step") && !disabled(host, "ask-step"))
	testing.expect(t, disabled(host, "use-view") && disabled(host, "run") && disabled(host, "select-all"))
}

@(test)
patient_demo_distinguishes_plans_events_and_corrections :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	w := E.workspace_new(&env)
	demo := E.patient_demo()
	ids := make([]string, len(demo.pages))
	for &page, i in demo.pages {
		c := capture(strings.join(page.lines[:], "\n"))
		c.documentId, c.documentDate = page.documentId, page.documentDate
		next, issue := E.workspace_add(w, c, &env)
		testing.expect_value(t, issue, "")
		if issue != "" {return}
		w = next
		ids[i] = w.captures[i].id
	}
	// The last record is a booking letter that predates the cancellation.
	testing.expect_value(t, len(w.captures), 12)
	testing.expect(t, w.captures[11].documentDate < w.captures[0].documentDate)
	testing.expect(t, w.captures[0].documentDate < w.captures[3].documentDate)
	testing.expect_value(t, w.captures[2].documentDate, w.captures[6].documentDate)
	testing.expect_value(t, len(E.workspace_search(w, "15 April 2024")), 2)
	testing.expect_value(t, len(E.workspace_search(w, "closure")), 6)
	testing.expect_value(t, len(E.workspace_search(w, "46.2 kg")), 2)
	testing.expect_value(t, len(E.workspace_search(w, "42.6 kg")), 1)
	details, err := json.parse(`{"details":{"format":"gguf"},"capabilities":["completion"],"model_info":{"test.context_length":16384},"template":"{{ .Prompt }}"}`, .JSON)
	testing.expect(t, err == .None)
	model := E.Workspace_Model{name = "reader:4b", digest = strings.repeat("a", 64)}
	for size in ([]int{8192, 16384}) {
		selected := ids[:6] if size == 8192 else ids
		info := E.object(E.object(details)["model_info"])
		info["test.context_length"] = f64(size)
		request, issue := E.workspace_request(w, selected, "question", demo.question, model, details, 0, 0)
		testing.expect_value(t, issue, "")
		testing.expect_value(t, len(request.sourceIds), len(selected))
	}
}
