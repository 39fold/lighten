package engine

import "core:encoding/json"
import "core:fmt"
import "core:slice"
import "core:strings"

Procedure :: struct {
	name, date: string,
	target:     bool,
}
Scope :: struct {
	start, end: string,
	procedures: []Procedure,
}
Source_Link :: struct {
	id, label, date: string,
}
Scope_View :: struct {
	summary, coverage, liveSummary: string,
	latestCandidates, coverageChecks: []string,
	demo: bool,
	timeline: []string,
	views: []Source_Link,
}

scope_problem :: proc(scope: Scope, date: string) -> string {
	if !valid_date(scope.start) || !valid_date(scope.end) ||
	   (scope.end != "" && scope.start > scope.end) || outside_scope(scope, date) {
		return "Check the review dates. The procedure must fall within the review period."
	}
	if len(scope.procedures) > 32 {return "Use at most 32 procedures."}
	targets := 0
	for p in scope.procedures {
		if !valid_date(p.date) || !valid_text(p.name, 100) ||
		   (!p.target && trim(p.name) == "" && p.date == "") {
			return "Give each procedure a name or date."
		}
		if p.target {
			targets += 1
			if p.date != date {return "Target date does not match this case."}
		}
	}
	if len(scope.procedures) > 0 && targets != 1 {
		return "Select exactly one procedure for this case."
	}
	return ""
}

scope_from :: proc(record: Record) -> (Scope, string) {
	found := false
	scope: Scope
	for e in record.history {
		o := object(e)
		if value_string(o["action"]) != "review_scope" {continue}
		if found || !exact_keys(o["scope"], []string{"procedures", "start", "end"}) {
			return {}, "Invalid review scope."
		}
		found = true
		data := object(o["scope"])
		rows, ok := data["procedures"].(json.Array)
		if !ok || len(rows) > 32 || !has_strings(data, []string{"start", "end"}, 10) {
			return {}, "Invalid procedure list."
		}
		for row in rows {
			p := object(row)
			_, flag := p["target"].(bool)
			if !flag || !exact_keys(row, []string{"name", "date", "target"}) ||
			   !has_strings(p, []string{"name", "date"}, 100) {
				return {}, "Invalid procedure."
			}
		}
		if json.unmarshal_string(encode(o["scope"]), &scope, .JSON) != nil {
			return {}, "Invalid review scope."
		}
	}
	return scope, scope_problem(scope, record.procedureDate)
}

scope_case :: proc(initial: Record, scope: Scope) -> (Record, string) {
	blank_target := len(scope.procedures) == 1 && scope.procedures[0] == (Procedure{target = true})
	if (blank_target || len(scope.procedures) == 0) && scope.start == "" && scope.end == "" {
		return initial, ""
	}
	record := initial
	for p in scope.procedures {if p.target {record.procedureDate = p.date}}
	if err := scope_problem(scope, record.procedureDate); err != "" {return {}, err}
	record.history = add(record.history, as_value(struct {
			at, action: string,
			scope:      Scope,
		}{record.created, "review_scope", scope}))
	return record, check_case(record)
}

stream_document :: proc(stream, name: string) -> (string, string) {
	if trim(name) == "" {return "", "Enter a document name."}
	if stream == "" {return name, ""}
	if !contains([]string{"Letter", "Ward", "Other"}, stream) {
		return "", "Choose a document type."
	}
	label := fmt.aprintf("[%s] %s", stream, name)
	if !valid_text(label, 160) {return "", "Shorten the document name."}
	return label, ""
}

display_date :: proc(date: string) -> string {
	return date if date != "" else "unknown"
}

outside_scope :: proc(s: Scope, date: string) -> bool {
	return date != "" && (date < s.start || s.end != "" && date > s.end)
}

scope_heading :: proc(s: Scope, date: string) -> string {
	target := "Procedure"
	for p in s.procedures {
		if p.target && p.name != "" {target = p.name}
	}
	if s.start == "" && s.end == "" {
		return fmt.aprintf("%s · %s | Review period unspecified", target, display_date(date))
	}
	return fmt.aprintf("%s · %s | Review from %s to %s", target, display_date(date), display_date(s.start), display_date(s.end))
}

scope_view :: proc(record: Record) -> Scope_View {
	s, _ := scope_from(record)
	view := Scope_View{demo = record.reference == "SYN-CHD-00481"}
	slice.sort_by(
		s.procedures,
		proc(a, b: Procedure) -> bool {return a.date != "" && (b.date == "" || a.date < b.date)},
	)
	view.timeline = make([]string, len(s.procedures))
	for p, i in s.procedures {
		suffix := " (review target)" if p.target else ""
		view.timeline[i] = fmt.aprintf("%s · %s%s", display_date(p.date), p.name, suffix)
	}
	view.summary = scope_heading(s, record.procedureDate)
	letters, ward, other, gaps := 0, 0, 0, 0
	for event in record.history {if value_string(object(event)["action"]) == "collection_gap" {gaps += 1}}
	view.views = make([]Source_Link, len(record.captures))
	for c, i in record.captures {
		switch {
		case strings.has_prefix(c.documentId, "[Letter] "): letters += 1
		case strings.has_prefix(c.documentId, "[Ward] "): ward += 1
		case: other += 1
		}
		outside := outside_scope(s, c.documentDate)
		view.views[i] = Source_Link {
			c.id,
			fmt.aprintf(
				"%s · %s · %s%s",
				display_date(c.documentDate),
				c.documentId,
				c.relation,
				" · outside review dates" if outside else "",
			),
			c.documentDate,
		}
	}
	slice.sort_by(
		view.views,
		proc(a, b: Source_Link) -> bool {return a.date != "" && (b.date == "" || a.date < b.date)},
	)
	view.coverage = fmt.aprintf(
		"Captured views · Letters %d · Ward notes %d · Other / unlabelled %d · Gaps %d",
		letters,
		ward,
		other,
		gaps,
	)
	if letters == 0 {view.coverageChecks = add(view.coverageChecks, "No views labelled as clinical letters. Check whether letters are missing or unlabelled.")}
	if ward == 0 {view.coverageChecks = add(view.coverageChecks, "No views labelled as ward notes. Check whether ward notes are missing or unlabelled.")}
	if gaps > 0 {view.coverageChecks = add(view.coverageChecks, "Collection was interrupted. Return to Read records to inspect logged gaps and check any missed views.")}
	fields := make(map[string]bool)
	latest: [dynamic]string
	for c in record.candidates {
		fields[c.field] = true
		if len(record.captures) > 0 && contains(c.captureIds, record.captures[len(record.captures)-1].id) {
			append(&latest, c.id)
		}
	}
	n := len(latest)
	view.latestCandidates = latest[max(0, n-6):]
	view.liveSummary = fmt.aprintf("%d retained views · %d fields with evidence. Nothing is sent to a database.", len(record.captures), len(fields))
	if n > 6 {view.liveSummary = fmt.aprintf("%s Showing 6 of %d passages from this view.", view.liveSummary, n)}
	return view
}
