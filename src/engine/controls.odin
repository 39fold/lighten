package engine

import "core:fmt"

// Browser resources remain in the host. Only their current availability crosses
// this boundary; no stream, file handle, Promise or DOM object enters WASM.
Controls_Host :: struct {
	hasCase, busy, formProblem, hasStream, sharingPending, hasRegion: bool,
	previewInterrupted, confirmed, preparingImage, pendingImage, writeBlocked, fileBacked: bool,
	reviewRequested: bool,
	session: Session_State,
}
Control_State :: struct {id: string, disabled: bool}
Controls_View :: struct {
	controls: []Control_State,
	runOCRHidden, manualCheckHidden, interrupted, sample, waiting: bool,
	saveLabel, reviewLabel, readingStatus: string,
}

workflow_controls :: proc(host: Controls_Host) -> Controls_View {
	s := host.session
	reading := s.mode == "reading"
	waiting := s.processing || s.pending > 0
	locked := reading || s.mode == "paused" || waiting
	view := Controls_View{sample = reading, waiting = waiting}
	for id in ([]string{"new-case", "reset", "restore", "add-more"}) {view.controls = add(view.controls, Control_State{id, host.busy})}
	view.controls = add(view.controls, Control_State{"step-open", host.hasCase || host.busy})
	view.controls = add(view.controls, Control_State{"step-capture", host.busy || !host.hasCase})
	for id in ([]string{"document-id", "document-date", "relation"}) {view.controls = add(view.controls, Control_State{id, locked})}
	view.controls = add(view.controls, Control_State{"same-patient", locked || host.preparingImage})
	view.controls = add(view.controls, Control_State{"start-session", host.writeBlocked || !host.hasStream || !host.hasRegion || host.previewInterrupted || !host.confirmed || host.busy || waiting || locked || host.preparingImage || host.pendingImage})
	view.controls = add(view.controls, Control_State{"pause-session", !reading})
	view.controls = add(view.controls, Control_State{"resume-session", host.writeBlocked || !host.hasStream || !host.hasRegion || s.mode != "paused" || waiting || host.busy})
	view.controls = add(view.controls, Control_State{"capture-now", !reading})
	view.controls = add(view.controls, Control_State{"change-document", !host.hasStream || waiting || host.busy})
	for id in ([]string{"preview-region", "set-region", "region-x", "region-y", "region-w", "region-h", "region-confirm"}) {view.controls = add(view.controls, Control_State{id, locked})}
	view.controls = add(view.controls, Control_State{"snapshot", !host.hasStream || host.busy || locked})
	for id in ([]string{"image-file", "synthetic-example"}) {view.controls = add(view.controls, Control_State{id, host.busy || locked})}
	view.controls = add(view.controls, Control_State{"run-ocr", host.writeBlocked || host.busy || locked || host.preparingImage || !host.pendingImage})
	view.controls = add(view.controls, Control_State{"apply-crop", host.busy || locked || host.preparingImage || !host.pendingImage})
	view.controls = add(view.controls, Control_State{"discard-pending", host.busy || locked || (!host.pendingImage && !host.preparingImage)})
	view.controls = add(view.controls, Control_State{"share-screen", host.busy || locked || host.sharingPending})
	view.controls = add(view.controls, Control_State{"stop-sharing", !host.hasStream && !host.sharingPending})
	for id in ([]string{"save-session", "export-csv"}) {view.controls = add(view.controls, Control_State{id, host.busy || waiting || host.formProblem})}
	for id in ([]string{"approve-next", "confirm-field", "next-field", "change-proposal", "change-reviewer"}) {view.controls = add(view.controls, Control_State{id, host.busy || waiting || reading || host.formProblem})}
	for id in ([]string{"interpretation-export", "interpretation-import"}) {view.controls = add(view.controls, Control_State{id, !host.hasCase || host.busy || waiting || reading || host.formProblem})}
	review_blocked := !host.hasCase || host.formProblem || host.reviewRequested || (host.busy && !reading && s.mode != "paused" && !waiting)
	for id in ([]string{"go-review", "go-review-bottom", "step-review"}) {view.controls = add(view.controls, Control_State{id, review_blocked})}
	view.controls = add(view.controls, Control_State{"choose-evidence-file", !host.hasCase || host.formProblem || host.busy || waiting || host.preparingImage})
	view.runOCRHidden = !host.pendingImage && !host.preparingImage
	view.manualCheckHidden = view.runOCRHidden
	view.saveLabel = "Save local evidence file" if host.fileBacked else "Download case to continue later"
	view.reviewLabel = "Finishing reads…" if host.reviewRequested else "Continue to review"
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
