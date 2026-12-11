package main

import E "../src/engine"
import "core:crypto"
import "core:encoding/json"
import "core:encoding/uuid"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"

INTERPRETATION_PROMPT :: E.INTERPRETATION_PROMPT
interpretation_output_schema :: E.interpretation_output_schema

// A protocol/temporal smoke workload with deliberately nonchronological sources.
// These are authored transcripts, not OCR results or an image-backed review case.
interpretation_probe_request :: proc() -> E.Interpretation_Request {
	fixture: struct {procedureDate: string, sources: []E.Interpretation_Source}
	if json.unmarshal_string(read("tests/fixtures/interpretation-probe.json"), &fixture, .JSON) != nil {fail("Invalid synthetic model probe.")}
	dict := dictionary()
	request := E.Interpretation_Request{schema = E.INTERPRETATION_REQUEST, caseId = "SYN-MODEL-PROBE", dictionaryHash = dict.sha256, procedureDate = fixture.procedureDate, sources = fixture.sources}
	for field in E.dictionary_fields(dict) {request.fields = E.add(request.fields, E.Interpretation_Field{field.field, field.name})}
	request.requestId = E.interpretation_id(request.caseId, request.dictionaryHash, request.procedureDate, E.interpretation_hashes(request.sources))
	return request
}
interpretation_example :: proc() {
	if len(os.args) != 4 || os.args[2] != "--output" {fail("Usage: model-example --output NEW_REQUEST.json")}
	request := E.encode(interpretation_probe_request())
	_, err := interpretation_parse_request(request, dictionary())
	if err != "" {fail(err)}
	file, create_err := os.open(os.args[3], {.Write, .Create, .Excl}, {.Read_User, .Write_User})
	if create_err != nil {fail("Choose a new output file; existing files are never overwritten.")}
	n, write_err := os.write(file, transmute([]byte)request)
	os.close(file)
	if write_err != nil || n != len(request) {fail("Synthetic probe write failed.")}
	fmt.println("Synthetic transcript probe written. It tests the model protocol; it is not an image-backed app case or clinical validation.")
}

loopback_endpoint :: proc(endpoint: string) -> bool {
	for prefix in ([]string{"http://127.0.0.1:", "http://[::1]:"}) {
		if !strings.has_prefix(endpoint, prefix) {continue}
		port := endpoint[len(prefix):]
		if len(port) == 0 || len(port) > 5 {return false}
		for c in port {if c < '0' || c > '9' {return false}}
		n, ok := strconv.parse_int(port)
		return ok && n > 0 && n <= 65535
	}
	return false
}

// No shell, curlrc, proxies, redirects, credentials, downloads or cloud fallback.
// Source text travels on stdin, never in process arguments or console output.
model_temp_file :: proc() -> (^os.File, string, os.Error) {
	directory, directory_err := os.temp_directory(context.allocator)
	if directory_err != nil {return nil, "", directory_err}
	defer delete(directory)
	context.random_generator = crypto.random_generator()
	for _ in 0..<8 {
		buffer: [36]byte
		id := uuid.to_string_buffer(uuid.generate_v4(), buffer[:])
		path := fmt.aprintf("%s%slighten-ollama-%s", directory, os.Path_Separator_String, id)
		file, err := os.open(path, {.Read, .Write, .Create, .Excl}, {.Read_User, .Write_User})
		if err == nil {return file, path, nil}
		delete(path)
		if err != .Exist {return nil, "", err}
	}
	return nil, "", .Exist
}
ollama_call :: proc(endpoint, path: string, body := "", timeout_seconds := 180) -> (string, string) {
	if !loopback_endpoint(endpoint) {return "", "Use an explicit loopback HTTP endpoint for the SSH tunnel."}
	if timeout_seconds < 15 || timeout_seconds > 600 {return "", "Model timeout must be between 15 and 600 seconds."}
	command := []string{"curl", "--disable", "--silent", "--show-error", "--fail-with-body", "--noproxy", "*", "--proto", "=http", "--max-redirs", "0", "--connect-timeout", "5", "--max-time", fmt.aprintf("%d", timeout_seconds), "--max-filesize", "512000"}
	input, temp_path, temp_err := model_temp_file()
	if temp_err != nil {return "", "Cannot prepare a temporary model request."}
	defer delete(temp_path)
	defer os.remove(temp_path)
	defer os.close(input)
	if body != "" {
		written, write_err := os.write(input, transmute([]byte)body)
		if write_err != nil || written != len(body) {return "", "Cannot write the temporary model request."}
		if _, seek_err := os.seek(input, 0, .Start); seek_err != nil {return "", "Cannot prepare model request input."}
		command = E.concat(command, []string{"--header", "Content-Type: application/json", "--data-binary", "@-"})
	}
	command = E.concat(command, []string{"--write-out", "\n%{http_code}", "--url", strings.concatenate({endpoint, path})})
	response_file, response_path, response_err := model_temp_file()
	if response_err != nil {return "", "Cannot prepare a bounded model response file."}
	defer delete(response_path)
	defer os.remove(response_path)
	defer os.close(response_file)
	process, launch_err := os.process_start({command = command, stdin = input, stdout = response_file})
	if launch_err != nil {return "", "Cannot start curl. Install/configure curl explicitly before using interpretation."}
	state, wait_err := os.process_wait(process, timeout = time.Duration(timeout_seconds+10)*time.Second)
	if wait_err != nil {
		_ = os.process_kill(process)
		_, _ = os.process_wait(process)
		return "", "Ollama transport timed out or failed; the curl process was stopped."
	}
	bytes, read_err := bounded_model_read(response_file, 512_004)
	if read_err != "" {return "", read_err}
	out := transmute([]byte)bytes
	status := "unavailable"
	if len(out) >= 4 && out[len(out)-4] == '\n' {status = strings.clone(string(out[len(out)-3:]))}
	if !state.success {
		delete(out)
		return "", fmt.aprintf("Ollama request failed (curl exit %d, HTTP %s). Check the tunnel/server and request time/size limits; no retry or fallback was made.", state.exit_code, status)
	}
	if status != "200" {delete(out); return "", "Ollama did not return HTTP 200. Redirects are not followed."}
	return string(out[:len(out)-4]), ""
}

bounded_model_read :: proc(file: ^os.File, limit: int) -> (string, string) {
	if _, err := os.seek(file, 0, .Start); err != nil {return "", "Cannot read model input/output."}
	buffer := make([]byte, limit+1)
	used := 0
	for used <= limit {
		n, err := os.read(file, buffer[used:])
		used += n
		if used > limit {delete(buffer); return "", "Model input/output exceeds its byte limit."}
		if err == .EOF || n == 0 && err == nil {
			result := strings.clone(string(buffer[:used]))
			delete(buffer)
			return result, ""
		}
		if err != nil {delete(buffer); return "", "Cannot read model input/output."}
	}
	unreachable()
}

interpretation_parse_request :: E.interpretation_parse_request

ollama_identity :: proc(endpoint, model: string) -> (string, string, string) {
	version_text, err := ollama_call(endpoint, "/api/version")
	if err != "" {return "", "", err}
	version: struct {version: string}
	if json.unmarshal_string(version_text, &version, .JSON) != nil || version.version == "" {return "", "", "Invalid Ollama version response."}
	tags_text, tags_err := ollama_call(endpoint, "/api/tags")
	if tags_err != "" {return "", "", tags_err}
	value, parse_err := json.parse(tags_text, .JSON)
	if parse_err != .None {return "", "", "Invalid Ollama model list."}
	for item in E.array(E.object(value)["models"]) {
		o := E.object(item)
		if E.value_string(o["name"]) != model {continue}
		digest := E.value_string(o["digest"])
		if !E.valid_source_hash(digest) || E.value_string(o["remote_model"]) != "" || E.value_string(o["remote_host"]) != "" || strings.contains(model, "cloud") {return "", "", "A locally installed model with a valid digest is required."}
		show, show_err := ollama_call(endpoint, "/api/show", E.encode(struct {model: string}{model}))
		if show_err != "" {return "", "", show_err}
		info, info_err := json.parse(show, .JSON)
		obj := E.object(info)
		if info_err != .None || E.value_string(obj["remote_model"]) != "" || E.value_string(obj["remote_host"]) != "" {return "", "", "Remote/cloud models are not allowed."}
		completion := false
		for capability in E.array(obj["capabilities"]) {if E.value_string(capability) == "completion" {completion = true}}
		if !completion {return "", "", "Choose a completion model, not an embedding model."}
		return digest, version.version, ""
	}
	return "", "", "The selected model is not installed. No model will be downloaded automatically."
}

interpretation_chat_body :: proc(request: E.Interpretation_Request, model: string) -> string {
	schema := interpretation_output_schema()
	// Conservatively budget one token per input UTF-8 byte plus output and chat
	// framing. Never trade context coverage for a smaller allocation silently.
	budget := len(E.encode(request))+len(INTERPRETATION_PROMPT)+len(E.encode(schema))+8192+512
	context_size := 16384 if budget <= 16384 else 32768
	assert(budget <= 32768)
	return E.encode(struct {
		model: string,
		messages: []struct {role, content: string},
		format: json.Value,
		stream, think: bool,
		options: struct {temperature: f64, seed, num_ctx, num_predict: int},
	}{model, {{"system", INTERPRETATION_PROMPT}, {"user", E.encode(request)}}, schema, false, false, {0, 0, context_size, 8192}})
}

interpretation_ollama_result :: proc(request: E.Interpretation_Request, model, digest, version, raw: string) -> (E.Interpretation_Result, string) {
	value, err := json.parse(raw, .JSON)
	o := E.object(value)
	done, done_ok := o["done"].(bool)
	message := E.object(o["message"])
	if err != .None || !done_ok || !done {return {}, "Ollama response was incomplete."}
	if E.value_string(o["done_reason"]) == "length" {return {}, "Ollama reached the output-token limit. No partial interpretation was accepted."}
	if E.value_string(o["done_reason"]) != "stop" {return {}, "Ollama did not report a normal completed response."}
	if E.value_string(o["model"]) != model || E.value_string(message["role"]) != "assistant" {return {}, "Ollama returned a different model or invalid message role."}
	content := E.value_string(message["content"])
	if len(content) > E.MAX_INTERPRETATION_RESULT {return {}, "Model output exceeds its size limit."}
	parsed, parse_err := json.parse(content, .JSON)
	if parse_err != .None || !E.exact_keys(parsed, []string{"findings"}) {return {}, "Model output does not match the required JSON schema."}
	findings, findings_err := E.interpretation_ground_output(E.object(parsed)["findings"], request.sources, request.fields)
	if findings_err != "" {return {}, findings_err}
	stamp := E.value_string(o["created_at"])
	// Ollama can include nanoseconds; save the same validated UTC precision as case timestamps.
	if len(E.regex_matches(stamp, `^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.[0-9]{1,9})?Z$`)) == 1 {stamp = strings.concatenate({stamp[:19], "Z"})}
	if !E.valid_timestamp(stamp) {return {}, "Invalid model response timestamp."}
	return {E.INTERPRETATION_RESULT, request.requestId, request.caseId, request.dictionaryHash, request.procedureDate, model, digest, version, stamp, E.interpretation_hashes(request.sources), findings}, ""
}

interpretation_command :: proc(diagnostic := false) {
	endpoint, model, input_path, output_path := "", "", "", ""
	diagnostic_path := ""
	synthetic := false
	timeout_seconds := 180
	i := 2
	for i < len(os.args) {
		key := os.args[i]
		if key == "--synthetic" {synthetic = true; i += 1; continue}
		if i+1 >= len(os.args) {fail("Each model option needs a value.")}
		value := os.args[i+1]
		switch key {
		case "--endpoint": endpoint = value
		case "--model": model = value
		case "--input": input_path = value
		case "--output": output_path = value
		case "--diagnostic-output": diagnostic_path = value
		case "--timeout-seconds":
			n, ok := strconv.parse_int(value)
			if !ok || n < 15 || n > 600 {fail("Model timeout must be between 15 and 600 seconds.")}
			timeout_seconds = n
		case: fail("Unknown model option.")
		}
		i += 2
	}
	if !loopback_endpoint(endpoint) || E.trim(model) == "" || !E.valid_text(model, 160) {fail("Specify --endpoint http://127.0.0.1:PORT and --model INSTALLED_MODEL.")}
	request: E.Interpretation_Request
	if !diagnostic {
		if !synthetic || input_path == "" || output_path == "" {fail("Interpretation requires --synthetic --input REQUEST.json --output NEW_RESULT.json.")}
		input_file, open_err := os.open(input_path)
		if open_err != nil {fail("Cannot read interpretation request.")}
		text, read_err := bounded_model_read(input_file, E.MAX_INTERPRETATION_INPUT)
		os.close(input_file)
		if read_err != "" {fail(read_err)}
		var_err: string
		request, var_err = interpretation_parse_request(text, dictionary())
		if var_err != "" {fail(var_err)}
		if os.exists(output_path) {fail("Output already exists. Choose a new result file.")}
		if diagnostic_path != "" && (diagnostic_path == output_path || os.exists(diagnostic_path)) {fail("Choose a separate, new synthetic diagnostic filename.")}
	}
	digest, version, identity_err := ollama_identity(endpoint, model)
	if identity_err != "" {fail(identity_err)}
	if diagnostic {fmt.printf("Ollama %s; installed completion model %s; SHA-256 %s. Inference/quality not measured.\n", version, model, digest); return}
	fmt.printf("Interpreting %d synthetic views using %s. No field is approved by this command.\n", len(request.sources), model)
	started := time.tick_now()
	raw, call_err := ollama_call(endpoint, "/api/chat", interpretation_chat_body(request, model), timeout_seconds)
	if call_err != "" {fail(call_err)}
	if diagnostic_path != "" {
		file, create_err := os.open(diagnostic_path, {.Write, .Create, .Excl}, {.Read_User, .Write_User})
		if create_err != nil {fail("Cannot create a new synthetic diagnostic file.")}
		n, write_err := os.write(file, transmute([]byte)raw)
		os.close(file)
		if write_err != nil || n != len(raw) {fail("Synthetic diagnostic write failed.")}
		fmt.println("Raw synthetic response saved separately for inspection; it is not an importable interpretation result.")
	}
	result, result_err := interpretation_ollama_result(request, model, digest, version, raw)
	if result_err != "" {fail(result_err)}
	after_digest, after_version, after_err := ollama_identity(endpoint, model)
	if after_err != "" || after_digest != digest || after_version != version {fail("Ollama/model identity changed during interpretation. Result was not written.")}
	// Exclusive creation avoids overwriting an intervening file or symlink.
	file, create_err := os.open(output_path, {.Write, .Create, .Excl}, {.Read_User, .Write_User})
	if create_err != nil {fail("Cannot create a new result file; existing files are never overwritten.")}
	bytes := E.encode(result)
	written, write_err := os.write(file, transmute([]byte)bytes)
	os.close(file)
	if write_err != nil || written != len(bytes) {fail("Result write failed; do not import the incomplete file.")}
	fmt.printf("Protocol checks passed for %d provisional findings in %.2f s. Import the result in paused Review and inspect every source.\n", len(result.findings), time.duration_seconds(time.tick_since(started)))
}
