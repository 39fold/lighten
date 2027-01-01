package engine

import "core:fmt"

// Browser resources remain in the host. Only their current availability crosses
// this boundary; no stream, file handle, Promise or DOM object enters WASM.
Controls_Host :: struct {
	hasCase, busy, formProblem, hasStream, sharingPending, hasRegion: bool,
	previewInterrupted, confirmed, preparingImage, pendingImage, writeBlocked, fileBacked: bool,
	reviewRequested, fictionalConfirmed: bool,
	step: string,
	session: Session_State,
}
Control_State :: struct {id: string, disabled: bool}
Controls_View :: struct {
	controls: []Control_State,
	runOCRHidden, manualCheckHidden, interrupted, sample, waiting: bool,
	saveLabel, reviewLabel, readingStatus: string,
}

control_group :: proc(controls: ^[dynamic]Control_State, disabled: bool, ids: ..string) {
	for id in ids {
		append(controls, Control_State{id, disabled})
	}
}

workflow_controls :: proc(host: Controls_Host) -> Controls_View {
	s := host.session
	reading := s.mode == "reading"
	waiting := s.processing || s.pending > 0
	locked := reading || s.mode == "paused" || waiting
	unread := host.preparingImage || host.pendingImage
	manual_blocked := host.busy || locked
	no_preview := host.preparingImage || !host.pendingImage
	no_region := !host.hasStream || !host.hasRegion
	save_blocked := host.busy || waiting || host.formProblem
	edit_blocked := save_blocked || reading
	can_finish := host.step == "review" || host.step == "finish"

	controls := make([dynamic]Control_State, 0, 56)
	control_group(&controls, host.busy, "new-case", "quick-demo", "demo-start", "reset", "restore", "add-more")
	control_group(&controls, host.hasCase || host.busy, "step-open")
	control_group(&controls, !host.hasCase || host.busy, "step-capture")
	control_group(&controls, locked, "document-id", "document-date", "relation", "source-stream")
	control_group(&controls, locked || host.preparingImage, "same-patient")

	start_blocked := host.writeBlocked || no_region || host.previewInterrupted ||
	                 !host.confirmed || manual_blocked || unread
	resume_blocked := host.writeBlocked || no_region || s.mode != "paused" || waiting || host.busy
	control_group(&controls, start_blocked, "start-session")
	control_group(&controls, resume_blocked, "resume-session")
	control_group(&controls, !reading, "pause-session", "capture-now")
	control_group(&controls, !host.hasStream || waiting || host.busy, "change-document")
	control_group(&controls, locked, "preview-region", "set-region", "region-x", "region-y", "region-w", "region-h", "region-confirm")
	control_group(&controls, !host.hasStream || manual_blocked, "snapshot")
	control_group(&controls, manual_blocked, "image-file", "demo-page")
	control_group(&controls, manual_blocked || no_preview || host.writeBlocked, "run-ocr")
	control_group(&controls, manual_blocked || no_preview, "apply-crop")
	control_group(&controls, manual_blocked || !unread, "discard-pending")
	control_group(&controls, manual_blocked || host.sharingPending, "share-screen")
	control_group(&controls, !host.hasStream && !host.sharingPending, "stop-sharing")

	// Review can request a pause while automatic reads drain. Approval waits.
	review_blocked := !host.hasCase || unread || host.formProblem || host.reviewRequested ||
	                  host.busy && !locked
	control_group(&controls, review_blocked, "go-review", "go-review-bottom", "step-review")
	control_group(&controls, save_blocked, "save-session", "export-csv")
	control_group(&controls, !host.hasCase || !can_finish || edit_blocked, "step-finish", "go-finish", "pass-finish")
	control_group(&controls, edit_blocked, "search-value", "approve-next", "confirm-field", "find-evidence",
	              "attach-source", "prepare-unknown", "next-field", "change-proposal", "change-reviewer")
	control_group(&controls, !host.hasCase || edit_blocked || !host.fictionalConfirmed, "interpretation-export", "interpretation-import")
	control_group(&controls, host.busy, "interpretation-synthetic")
	control_group(&controls, !host.hasCase || save_blocked || host.preparingImage, "choose-evidence-file")

	view := Controls_View{
		controls = controls[:],
		sample = reading,
		waiting = waiting,
		runOCRHidden = !unread,
		manualCheckHidden = !unread,
	}
	view.saveLabel = "Save local evidence file" if host.fileBacked else "Save case"
	view.reviewLabel = "Finishing reads…" if host.reviewRequested else "Continue to review"
	if unread {view.reviewLabel = "Read or discard the screenshot first"}
	status := "Reading automatically as you scroll" if reading else "Collection paused" if s.mode == "paused" else "Collection stopped"
	reason := s.reason if s.reason != "" else "Window sharing is separate from collection."
	repeat := ""
	if reading {
		if s.viewStatus == "read" {repeat = "This exact view was already read; skipping repeat OCR. "}
		else if s.viewStatus == "pending" {repeat = "This exact view is already waiting or being read. "}
	}
	processing := "Reading a screenshot. " if s.processing else ""
	pending := fmt.aprintf("%d waiting. ", s.pending) if s.pending > 0 else ""
	view.readingStatus = fmt.aprintf("%s. %s %s%s%sPause before changing document or case. Only visible views are collected.", status, reason, repeat, processing, pending)
	view.interrupted = s.reason != "" && (reading || s.mode == "paused")
	return view
}
