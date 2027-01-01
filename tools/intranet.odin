package main

import E "../src/engine"
import "core:strings"

// Keep the offline release untouched. Pin the hosted copy's CSP and destination
// together, without adding a configuration request or a second runtime asset.
intranet_page :: proc(page, origin: string) -> (string, string) {
	if !E.workspace_gateway(origin) {
		return "", "Use a lowercase HTTPS origin, e.g. https://lighten.example.org, without a path or trailing slash."
	}
	marker :: `data-intranet=""`
	local :: "http://127.0.0.1:11434/api/"
	policy :: "connect-src http://127.0.0.1:11434/api/status http://127.0.0.1:11434/api/tags http://127.0.0.1:11434/api/show http://127.0.0.1:11434/api/chat;"
	if strings.count(page, marker) != 1 || strings.count(page, policy) != 1 || strings.count(page, "connect-src ") != 1 {
		return "", "Expected an unmodified standalone Lighten.html with its four local model routes."
	}
	gateway := strings.concatenate({origin, "/lighten-ai/api/"})
	html := replace(page, policy, replace(policy, local, gateway))
	html = replace(html, marker, strings.concatenate({`data-intranet="`, origin, `"`}))
	if len(html) > 15_000_000 {return "", "Intranet page exceeds the 15 MB budget."}
	return html, ""
}
