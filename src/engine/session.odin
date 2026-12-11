package engine

import "core:fmt"

// Pure collection policy. The browser adapter owns promises, AbortControllers,
// screenshot objects and clocks; it reports their outcomes here.
Session_State :: struct {mode: string, pending: int, processing: bool, reason, viewStatus: string}
Session :: struct {
	mode: string,
	pending: int,
	processing: bool,
	generation: int,
	documentId: string,
	reason: string,
	signature, lastSubmitted: Maybe(string),
	stableSince: f64,
	lastObserved: Maybe(f64),
	settleMs, maxPending, gapMs: int,
	captureEveryMs: int,
	lastCaptured: f64,
	backlog: bool,
	// Transient, per confirmed document. Never serialize these into a case file.
	activeSignatures, completedSignatures: []string,
	viewStatus: string,
}

Session_Event :: struct {kind, reason, documentId: string}
Session_Result :: struct {session: Session, events: []Session_Event, accept, abort: bool}
session_new :: proc(settle_ms := 1000, max_pending := 2, gap_ms := 2500, capture_every_ms := 3000) -> Session {
	return Session{mode = "idle", settleMs = settle_ms, maxPending = max_pending, gapMs = gap_ms, captureEveryMs = capture_every_ms}
}

session_state :: proc(s: Session) -> Session_State {
	return {s.mode, s.pending, s.processing, s.reason, s.viewStatus}
}

session_reset_view :: proc(s: ^Session, now: f64) {
	s.signature = nil
	s.lastSubmitted = nil
	s.stableSince = now
	s.lastObserved = nil
	s.lastCaptured = now
	s.backlog = false
	s.viewStatus = ""
}

session_view_status :: proc(s: Session, signature: Maybe(string)) -> string {
	if value, ok := signature.?; ok {
		if contains(s.completedSignatures, value) {return "read"}
		if contains(s.activeSignatures, value) {return "pending"}
	}
	return ""
}

session_backlog :: proc(result: ^Session_Result) {
	s := &result.session
	if !s.backlog {
		s.backlog = true
		s.reason = "OCR is behind. Reading continues automatically; some intermediate views may be missed. Revisit collection gaps before approving fields."
		result.events = add(result.events, Session_Event{"gap", s.reason, s.documentId})
	}
}

session_pause :: proc(result: ^Session_Result, reason: string, gap: bool) {
	s := &result.session
	if s.mode != "reading" && !(gap && s.mode == "paused") {
		return
	}
	s.mode = "paused"
	s.reason = reason
	result.events = add(result.events, Session_Event{"gap" if gap else "paused", reason, s.documentId})
}

session_transition :: proc(current: Session, action: string, now: f64, document_id := "", confirmed := false, reason := "", gap := false, signature: Maybe(string) = nil, generation := -1, retained := false) -> (Session_Result, string) {
	result := Session_Result{session = current}
	s := &result.session
	switch action {
	case "start":
		if s.processing || s.pending > 0 {
			return {}, "Wait for pending screenshots before starting a session."
		}
		if s.mode == "reading" || s.mode == "paused" {
			return {}, "Stop the current session before starting another document."
		}
		if trim(document_id) == "" || !confirmed {
			return {}, "Confirm the document and case before starting."
		}
		s.generation += 1
		s.documentId = document_id
		s.mode = "reading"
		s.reason = ""
		s.activeSignatures = nil
		s.completedSignatures = nil
		session_reset_view(s, now)
		result.events = add(result.events, Session_Event{"started", "", document_id})
	case "pause":
		session_pause(&result, "Paused by user." if reason == "" else reason, gap)
	case "resume":
		if s.mode != "paused" {
			return {}, "Start a reading session first."
		}
		if s.pending > 0 || s.processing {
			return {}, "Wait for pending screenshots before resuming."
		}
		s.mode = "reading"
		s.reason = ""
		session_reset_view(s, now)
		result.events = add(result.events, Session_Event{"resumed", "", s.documentId})
	case "stop":
		if s.mode == "idle" || s.mode == "stopped" {
			return result, ""
		}
		if s.processing || s.pending > 0 {
			result.events = add(result.events, Session_Event{"gap", "Stopped before pending screenshots finished. Revisit those views.", s.documentId})
		}
		s.generation += 1
		s.pending = 0
		s.activeSignatures = nil
		s.completedSignatures = nil
		s.viewStatus = ""
		s.mode = "stopped"
		s.reason = "Sharing stopped." if reason == "" else reason
		result.abort = true
		result.events = add(result.events, Session_Event{"stopped", s.reason, s.documentId})
	case "observe":
		if s.mode != "reading" {
			return result, ""
		}
		if last, ok := s.lastObserved.?; ok && now-last > f64(s.gapMs) {
			session_pause(&result, "Capture was delayed or suspended. Revisit views seen during the interruption.", true)
			return result, ""
		}
		s.lastObserved = now
		if s.signature != signature {
			s.signature = signature
			s.stableSince = now
			// Suppress repeat attempts only while staying on this visit. Successful
			// and pending history handle revisits; unsuccessful views remain retryable.
			s.lastSubmitted = nil
		}
		s.viewStatus = session_view_status(s^, signature)
		if s.viewStatus != "" {return result, ""}
		if signature == s.lastSubmitted || (!s.backlog && now-s.stableSince < f64(s.settleMs) && now-s.lastCaptured < f64(s.captureEveryMs)) {
			return result, ""
		}
		if s.pending >= s.maxPending {
			session_backlog(&result)
			return result, ""
		}
		result.accept = true
	case "submit":
		if s.mode != "reading" {
			return {}, "Start or resume collection before capturing a view."
		}
		if session_view_status(s^, signature) != "" {return result, ""}
		if s.pending >= s.maxPending {
			session_backlog(&result)
			return result, ""
		}
		s.lastSubmitted = signature
		s.lastCaptured = now
		if value, ok := signature.?; ok {s.activeSignatures = add(s.activeSignatures, value)}
		if s.backlog {s.backlog = false; s.reason = ""}
		s.pending += 1
		result.accept = true
	case "begin":
		if s.processing || s.pending == 0 {
			return result, ""
		}
		s.pending -= 1
		s.processing = true
		result.accept = true
	case "finish":
		s.processing = false
		if generation == s.generation {
			if value, ok := signature.?; ok {
				for active, i in s.activeSignatures {
					if active != value {continue}
					s.activeSignatures = concat(s.activeSignatures[:i], s.activeSignatures[i+1:])
					// Failed, blank, cancelled and unretained reads never become cache hits.
					if retained && !contains(s.completedSignatures, value) {
						if len(s.completedSignatures) >= MAX_CAPTURES {
							s.completedSignatures = s.completedSignatures[1:]
						}
						s.completedSignatures = add(s.completedSignatures, value)
					}
					break
				}
				s.viewStatus = session_view_status(s^, s.signature)
			}
		}
	case "failure":
		if generation == s.generation {
			session_pause(&result, fmt.aprintf("Screenshot could not be read: %s Revisit this view.", reason), true)
		}
	case "event_failure":
		if s.mode != "stopped" {
			s.mode = "paused"
			s.reason = "The collection event could not be saved. Download your work before continuing."
		}
	case:
		return {}, "Invalid collection transition."
	}
	return result, ""
}
