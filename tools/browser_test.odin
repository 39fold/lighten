package main

import "core:encoding/base64"
import "core:mem"
import "core:strings"
import "core:testing"

@(test) browser_report_requires_one_valid_structured_result :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	for status in ([]string{"passed", "failed", "running"}) {
		expected := strings.concatenate({`{"schema":"lighten-browser-report/1","functional":{"status":"`, status, `"}}`})
		dom := strings.concatenate({`<pre data-browser-report="`, base64.encode(transmute([]byte)expected), `"></pre>`})
		actual, actual_status, err := browser_report(dom)
		testing.expect_value(t, err, "")
		testing.expect_value(t, actual, expected)
		testing.expect_value(t, actual_status, status)
		_, _, duplicate_err := browser_report(strings.concatenate({dom, dom}))
		testing.expect(t, duplicate_err != "")
	}
	for invalid in ([]string{"", "{}", "not JSON", `{"schema":"other","functional":{"status":"passed"}}`, `{"schema":"lighten-browser-report/1","functional":{"status":"unknown"}}`}) {
		dom := strings.concatenate({`<pre data-browser-report="`, base64.encode(transmute([]byte)invalid), `"></pre>`})
		_, _, err := browser_report(dom)
		testing.expect(t, err != "")
	}
	diagnostic := `{"schema":"lighten-browser-report/1","harnessRevision":"2026-12-07.2","functional":{"status":"running","activeStage":"Sharing: close the imported case and open the first test case","checks":[]}}`
	diagnostic_dom := strings.concatenate({`<pre data-browser-report="`, base64.encode(transmute([]byte)diagnostic), `"></pre>`})
	actual, status, diagnostic_err := browser_report(diagnostic_dom)
	testing.expect_value(t, diagnostic_err, "")
	testing.expect_value(t, actual, diagnostic)
	testing.expect_value(t, status, "running")
	_, _, missing_err := browser_report("<pre>ALL BROWSER CHECKS PASSED</pre>")
	testing.expect(t, missing_err != "")
}

@(test) browser_console_requires_one_complete_terminal_report :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	for status in ([]string{"passed", "failed", "running"}) {
		report := strings.concatenate({`{"schema":"lighten-browser-report/1","functional":{"status":"`, status, `"}}`})
		message := strings.concatenate({"LIGHTEN_BROWSER_REPORT:", base64.encode(transmute([]byte)report), ":END"})
		log := strings.concatenate({`[123:456:INFO:CONSOLE:1] "`, message, `", source: file:///fictional.html (1)`})
		actual, actual_status, err := browser_console_report(log)
		if status == "running" {
			testing.expect(t, err != "")
		} else {
			testing.expect_value(t, err, "")
			testing.expect_value(t, actual, report)
			testing.expect_value(t, actual_status, status)
		}
		_, _, duplicate_err := browser_console_report(strings.concatenate({log, log}))
		testing.expect(t, duplicate_err != "")
		_, _, partial_err := browser_console_report(message[:len(message)-1])
		testing.expect(t, partial_err != "")
	}
	for invalid in ([]string{"", "ALL BROWSER CHECKS PASSED", "LIGHTEN_BROWSER_REPORT:YWJj:END", "LIGHTEN_BROWSER_REPORT:AAAA:END"}) {
		_, _, err := browser_console_report(invalid)
		testing.expect(t, err != "")
	}
}
