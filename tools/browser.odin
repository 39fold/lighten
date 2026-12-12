package main

import "core:os"
import "core:strings"
import "core:time"

BROWSER_REPORT_PATTERN :: `LIGHTEN_BROWSER_REPORT:([A-Za-z0-9+/=]+):END`
BROWSER_LOG_LIMIT :: 4_000_000

browser_console_report :: proc(log: string) -> (string, string, string) {
	report, status, err := browser_report(log, BROWSER_REPORT_PATTERN)
	if err != "" {return "", "", err}
	if status == "running" {return "", "", "Browser completion report is still running."}
	return report, status, ""
}

// Virtual time races real OCR workers. Wait for the harness's terminal report
// instead, using a real deadline and bounded logs. No driver or server is needed.
run_browser_process :: proc(path, url: string) -> (string, string, string) {
	log_path := "reports/local/browser-console.log"
	log, log_err := os.create(log_path)
	if log_err != nil {return "", "", "Cannot create browser console log."}
	defer os.close(log)
	buffer := make([]byte, BROWSER_LOG_LIMIT)
	defer delete(buffer)
	process, launch_err := os.process_start({command = []string{path, "--headless", "--enable-logging=stderr", "--disable-background-networking", url}, stdout = log, stderr = log})
	if launch_err != nil {
		return "", "", "BLOCKED: no sandbox-capable Chromium available. Set LIGHTEN_BROWSER_PATH, or open reports/local/browser-check.html."
	}
	reaped := false
	defer {
		if !reaped {
			_ = os.process_terminate(process)
			if _, err := os.process_wait(process, timeout = 5*time.Second); err != nil {
				_ = os.process_kill(process)
				_, _ = os.process_wait(process)
			}
		}
	}
	started := time.tick_now()
	for time.tick_since(started) < 240*time.Second {
		size, size_err := os.file_size(log)
		if size_err != nil || size > BROWSER_LOG_LIMIT {return "", "", "Browser console log is unreadable or exceeds 4 MB."}
		used, read_err := os.read_at(log, buffer[:int(size)], 0)
		if read_err != nil {return "", "", "Cannot read browser console log."}
		text := string(buffer[:used])
		complete := strings.contains(text, "LIGHTEN_BROWSER_REPORT:") && strings.contains(text, ":END")
		report, status, report_err: string
		if complete {report, status, report_err = browser_console_report(text)}
		if complete {return report, status, report_err}
		// A nonblocking wait closes the process handle only when Chrome has exited.
		_, wait_err := os.process_wait(process, timeout = 0)
		if wait_err != .Timeout {
			reaped = wait_err == nil
			return "", "", "BLOCKED/FAILED: browser exited before a valid completion report. Inspect reports/local/browser-console.log; do not disable sandboxing."
		}
		time.sleep(100*time.Millisecond)
	}
	return "", "", "Browser check timed out without a valid completion report. Inspect reports/local/browser-console.log."
}
