
      (function () {
        "use strict";
        if (globalThis.LightenBootError) {
          const summary = document.getElementById("error-summary");
          summary.textContent = globalThis.LightenBootError;
          summary.hidden = false;
          for (const control of document.querySelectorAll("button,input,select,textarea")) control.disabled = true;
          summary.focus();
          return;
        }
        const C = LightenCore,
          A = LightenAssets,
          dictionary = A.dictionary;
        const $ = (name) => document.getElementById(name);
        let record = null,
          selected = "",
          step = "open",
          pendingImage = "",
          sourceId = "";
        let stream = null,
          sharingGeneration = 0,
          sharingPending = false,
          busy = false,
          imageGeneration = 0,
          preparingImage = false;
        let revision = 0,
          acknowledgedRevision = -1,
          downloadedRevision = -1;
        let region = null, previewFrame = null, sampleTimer = null,
          sampling = false, sourceCandidateId = "", caseGeneration = 0, formProblem = false,
          feedbackCaptureId = "", previousSourceId = "", nextSourceId = "";
        let previewTimer = null, previewInterrupted = false;
        let workflowState = C.workflowNew(), reviewView = null, viewRecord = null;
        let closingCase = false;
        let captureListLimit = 50, sourceLoadGeneration = 0, dialogLoadGeneration = 0;
        const session = new LightenSession.ReadingSession({
          process: (input, context) => readCapture(input, { ...context, automatic: true }),
          onState: () => syncSession(),
          onEvent: (type, metadata) => {
            if (!record) return;
            try {
              record = C.recordCollectionEvent(record, type, metadata);
              changed();
              renderCapacity();
            } catch (error) {
              workflowAction("cancel_review");
              displayError(error);
              return false;
            }
          },
        });
        const el = (tag, value, className = "") => {
          const node = document.createElement(tag);
          if (value !== undefined) node.textContent = value;
          if (className) node.className = className;
          return node;
        };
        function notice(message) {
          $("notice").textContent = message;
        }
        function clearOCRFeedback() {
          feedbackCaptureId = "";
          $("ocr-feedback").hidden = true;
          $("ocr-feedback").removeAttribute("data-status");
          $("ocr-feedback-message").textContent = "";
        }
        function showOCRFeedback(captureId) {
          const assessment = C.assessCapture(record, captureId);
          feedbackCaptureId = captureId;
          $("ocr-feedback").dataset.status = assessment.status;
          // Keep an unchanged warning stable while collecting scrolling fragments.
          if ($("ocr-feedback-message").textContent !== assessment.message)
            $("ocr-feedback-message").textContent = assessment.message;
          $("ocr-feedback").hidden = assessment.status === "audit_evidence";
        }
        function clearErrors() {
          $("error-summary").hidden = true;
          for (const node of document.querySelectorAll(".inline-error"))
            node.remove();
          for (const input of document.querySelectorAll("[aria-invalid]")) {
            input.removeAttribute("aria-invalid");
            const ids = (input.getAttribute("aria-describedby") || "")
              .split(" ")
              .filter((id) => id && !id.startsWith("error-"));
            if (ids.length)
              input.setAttribute("aria-describedby", ids.join(" "));
            else input.removeAttribute("aria-describedby");
          }
        }
        function failure(message, control) {
          const error = Error(message);
          error.control = control;
          throw error;
        }
        function displayError(error) {
          const message = error.message || String(error);
          let control = error.control;
          clearErrors();
          $("error-summary").textContent = message;
          $("error-summary").hidden = false;
          if (control && $(control)) {
            const input = $(control);
            if ($("correction-editor").contains(input)) setCorrectionMode(true);
            if (control === "reviewer") setReviewerEntry(true);
            for (
              let parent = input.parentElement;
              parent;
              parent = parent.parentElement
            )
              if (parent.tagName === "DETAILS") parent.open = true;
            input.setAttribute("aria-invalid", "true");
            const hint = el("p", message, "inline-error");
            hint.id = "error-" + control;
            input.after(hint);
            input.setAttribute(
              "aria-describedby",
              (
                (input.getAttribute("aria-describedby") || "") +
                " " +
                hint.id
              ).trim(),
            );
            input.focus();
            input.scrollIntoView({ block: "center", behavior: "auto" });
          } else {
            $("error-summary").focus();
          }
        }
        const guard = (fn) => async (event) => {
          try {
            await fn(event);
          } catch (error) {
            displayError(error);
          }
        };
        function requireCase() {
          if (!record) failure("Open a case first.", "reference");
        }
        function workflowAction(action, args = {}) {
          const result = C.workflow(record, workflowState, { action, ...args }, {
            busy, reading: session.state.mode === "reading", processing: session.state.processing,
            pending: session.state.pending, formProblem,
          });
          workflowState = result.state;
          selected = workflowState.selected;
          step = workflowState.step;
          if (result.record) record = result.record;
          if (result.changed) changed();
          reviewView = result.view; viewRecord = record;
          if (result.error) {
            const error = Error(result.error); error.control = result.control; error.pause = result.pause;
            throw error;
          }
          return result;
        }
        function currentReview() {
          if (!reviewView || viewRecord !== record) workflowAction("refresh");
          return reviewView;
        }
        function focusResult(result) {
          if (result.focus) $(result.focus).focus();
          if (result.notice) notice(result.notice);
        }
        const changed = () => {
          revision += 1;
          $("download-ack").checked = false;
          $("download-ack-row").hidden = true;
          renderSaveState();
        };
        function renderSaveState() {
          $("save-state").textContent =
            revision === acknowledgedRevision
              ? "Case download acknowledged. Further edits stay in this browser until downloaded again."
              : "Changes are kept in this browser. Download the case file to keep your work.";
        }
        function setBusy(value) {
          busy = closingCase || value;
          $("ocr-progress").hidden = !busy;
          syncSession();
        }
        function paintStep(focus = true) {
          clearErrors();
          for (const name of ["open", "capture", "review"]) {
            $(name + "-panel").hidden = name !== step;
            if (name === step) $("step-" + name).setAttribute("aria-current", "step");
            else $("step-" + name).removeAttribute("aria-current");
          }
          $("active-case").hidden = !record;
          $("step-open").disabled = !!record || busy;
          $("step-capture").disabled = !record || busy;
          $("step-review").disabled = !record || busy;
          if (step === "review") renderReview();
          if (focus) $(step === "open" ? "case-heading" : step + "-heading").focus();
          syncSession();
        }
        function showStep(next, focus = true) {
          let result;
          try { result = workflowAction("navigate", { target: next }); }
          catch (error) { if (error.pause) session.pause("Paused for review."); throw error; }
          if (result.pause) session.pause("Paused for review.");
          paintStep(focus);
        }
        function requestReview() {
          const result = workflowAction("request_review");
          if (result.pause) session.pause("Finishing collected views for review.");
          syncSession();
          if (workflowState.reviewRequested) notice("Finishing pending reads. Review will open automatically.");
        }
        function finishRequestedReview() {
          if (!workflowState.reviewRequested || busy || session.state.processing || session.state.pending) return;
          const result = workflowAction("finish_review");
          if (result.navigated) { paintStep(); focusResult(result); }
        }
        function renderCase() {
          $("case-info").textContent = record
            ? record.reference +
              " · Procedure " +
              (record.procedureDate || "date not specified")
            : "";
          $("confirm-case-name").textContent = record?.reference || "this case";
          $("sharing-case-name").textContent = record?.reference || "this case";
          $("reference").disabled = !!record;
          $("procedure-date").disabled = !!record;
          $("capture-count").textContent = record
            ? "(" + record.captures.length + " images)"
            : "";
          $("capture-list-count").textContent = record
            ? "(" + record.captures.length + ")"
            : "";
          renderSaveState();
          renderCapacity();
          renderLiveEvidence();
          $("captures").replaceChildren();
          const captures = record?.captures || [];
          $("more-captures").hidden = captures.length <= captureListLimit;
          for (const cap of captures.slice(-captureListLimit)) {
            const row = el("div", undefined, "capture-row");
            row.append(
              el(
                "span",
                cap.documentId + " · " + (cap.documentDate || "date unknown"),
              ),
            );
            const button = el("button", "View image");
            button.setAttribute("aria-label", "View image: " + cap.documentId);
            button.onclick = () => openSource(cap.id);
            row.append(button);
            $("captures").append(row);
          }
        }
        function renderLiveEvidence() {
          const captures = record?.captures || [], candidates = record?.candidates || [];
          const latest = captures.at(-1);
          $("live-evidence").hidden = !stream && !latest;
          $("live-findings").replaceChildren();
          if (!record) { $("live-summary").textContent = ""; return; }
          $("live-summary").textContent = `${captures.length} retained views · ${new Set(candidates.map(c => c.field)).size} fields with evidence. Nothing is sent to a database.`;
          const matches = latest ? candidates.filter(c => c.captureIds.includes(latest.id)).slice(-6) : [];
          if (!matches.length) {
            $("live-findings").append(el("p", latest ? "No dictionary passages in the latest read. Its text and image remain available for review." : "Waiting for the first automatic read. The live preview updates independently of OCR.", "muted"));
          }
          const owner = caseGeneration;
          for (const candidate of matches) {
            const article = el("article", undefined, "candidate");
            article.append(
              el("p", candidate.field + " " + record.fields.find(f => f.field === candidate.field).name, "source-label"),
              el("p", candidate.documentId + " · " + (candidate.documentDate || "date unknown"), "muted"),
              highlightedQuote(candidate),
            );
            const tags = el("div", undefined, "tags");
            for (const flag of candidate.flags.slice(0, 4)) tags.append(el("span", flag, "tag"));
            const inspect = el("button", "Inspect source image"); inspect.type = "button";
            inspect.onclick = guard(() => {
              if (owner !== caseGeneration || !record?.captures.some(c => c.id === latest.id)) return;
              sourceCandidateId = candidate.id; openSource(latest.id);
            });
            article.append(tags, inspect); $("live-findings").append(article);
          }
        }
        function renderTable() {
          const view = currentReview();
          $("record-rows").replaceChildren();
          for (const field of view.rows) {
            const row = el("tr");
            if (field.field === selected) row.className = "selected";
            const name = el("td"), button = el("button", field.field + " " + field.name);
            button.setAttribute("aria-label", "Review " + field.field + " " + field.name);
            button.setAttribute("aria-pressed", String(field.field === selected));
            button.onclick = () => selectField(field.field); name.append(button);
            const status = el("td"); status.append(el("span", field.status, field.className));
            row.append(name, el("td", field.value || "—"), status); $("record-rows").append(row);
          }
          if (!view.rows.length) {
            const row = el("tr"), cell = el("td", "No fields match this filter.");
            cell.colSpan = 3; row.append(cell); $("record-rows").append(row);
          }
          $("progress-text").textContent = view.progress;
          $("review-progress").max = view.total;
          $("review-progress").value = view.total - view.remaining;
          $("review-guidance").hidden = !view.remaining;
          $("review-guidance").textContent = view.guidance;
          $("review-complete").hidden = view.remaining !== 0;
        }
        function readForm() {
          return {
            status: $("decision").value,
            value: $("value").value,
            code: $("code").value,
            reviewer: $("reviewer").value,
            note: $("review-note").value,
            evidence: [
              ...document.querySelectorAll(".evidence-checkbox:checked"),
            ].map((input) => input.value),
          };
        }
        function paintEditorState() {
          const view = currentReview().editor;
          $("correction-editor").hidden = !view.correcting;
          $("change-proposal").setAttribute("aria-expanded", String(view.correcting));
          $("change-proposal").textContent = view.correcting ? "Hide corrections" : "Change";
          if (view.field) $("change-proposal").setAttribute("aria-label", `${view.correcting ? "Hide corrections" : "Change decision"} for ${view.field} ${view.name}`);
          $("reviewer-entry").hidden = !view.reviewerEntry;
          $("reviewer-summary").hidden = view.reviewerEntry;
          $("change-reviewer").hidden = view.reviewerEntry;
          $("change-reviewer").setAttribute("aria-expanded", String(view.reviewerEntry));
          $("reviewer-summary").textContent = `Reviewer: ${view.decision.reviewer}`;
        }
        function setCorrectionMode(open) { workflowAction("corrections", { open }); paintEditorState(); }
        function setReviewerEntry(open) { workflowAction("reviewer", { open }); paintEditorState(); }
        function updateProposalSummary() {
          const view = currentReview().editor, decision = view.decision;
          $("proposal-summary").textContent = view.summary;
          $("proposal-details").replaceChildren();
          if (decision.code.trim()) $("proposal-details").append(el("p", `Reviewed code: ${decision.code}`));
          if (decision.note.trim()) $("proposal-details").append(el("p", `Decision note: ${decision.note}`));
          for (const option of document.querySelectorAll(".proposal-option"))
            option.checked = decision.status === "accepted" && option.value === decision.value && decision.evidence.includes(option.dataset.candidateId);
        }
        function retainForm(action = "edit", control = "") {
          try {
            workflowAction(action, { decision: readForm(), control });
            formProblem = false; clearErrors();
            const decision = currentReview().editor.decision;
            $("decision").value = decision.status;
            if (action === "outcome") {
              $("value").value = decision.value; $("code").value = decision.code;
              $("coding-details").open = currentReview().editor.codeDetails;
            }
            renderTable(); renderFieldState(); updateProposalSummary();
          } catch (error) {
            formProblem = true; changed();
            $("discard-edit").hidden = false;
            $("field-state").textContent = "Edit could not be retained";
            error.message = "The current edit could not be kept. Shorten it or discard the edit before saving/exporting. " + error.message;
            displayError(error);
          }
          syncSession();
        }
        function renderFieldState() {
          const view = currentReview().editor;
          $("field-position").textContent = view.position;
          $("field-state").textContent = view.stateLabel;
          $("field-state").className = view.stateClass;
          $("discard-edit").hidden = !view.pending;
          $("field-save-hint").textContent = view.saveHint;
        }
        function selectionWithinQuote(quote) {
          const selection = globalThis.getSelection();
          if (!selection || selection.rangeCount !== 1 || selection.isCollapsed)
            throw Error("Select text within this source passage first.");
          const range = selection.getRangeAt(0);
          if (!quote.contains(range.startContainer) || !quote.contains(range.endContainer))
            throw Error("The selection must stay within one source passage.");
          const prefix = document.createRange();
          prefix.selectNodeContents(quote);
          prefix.setEnd(range.startContainer, range.startOffset);
          const start = prefix.toString().length;
          prefix.setEnd(range.endContainer, range.endOffset);
          const end = prefix.toString().length;
          if (start >= end || quote.textContent.slice(start, end) !== range.toString())
            throw Error("The selected text could not be matched to this source passage.");
          return { start, end };
        }
        function prepareSourceWording(candidate, selection, feedback, owner) {
          try {
            requireCase();
            if (owner !== caseGeneration) failure("This source belongs to an earlier field view. Reopen the field.");
            workflowAction("wording", { candidateId: candidate.id, selection, decision: readForm() });
            clearErrors();
            renderReview();
            $("proposal-summary").focus();
            notice("Source wording prepared as an unapproved draft. Check it before approving.");
          } catch (error) {
            feedback.textContent = error.message + (selection ? " Use source wording to keep the full passage and its qualifiers." : "");
            notice(feedback.textContent);
          }
        }
        function highlightedQuote(candidate) {
          const node = el("p", undefined, "quote");
          // Imported hints are untrusted; keep presentation regex size bounded.
          const terms = candidate.matches.filter(term => term.length <= 256).slice(0, 128).sort(
            (a, b) => b.length - a.length,
          );
          if (!terms.length) {
            node.textContent = candidate.snippet;
            return node;
          }
          const escaped = terms.map((term) =>
            term.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"),
          );
          // Matching here is presentation only; build DOM text nodes, never insert HTML.
          const re = new RegExp(escaped.join("|"), "gi");
          let position = 0;
          for (const match of candidate.snippet.matchAll(re)) {
            node.append(
              document.createTextNode(
                candidate.snippet.slice(position, match.index),
              ),
              el("mark", match[0]),
            );
            position = match.index + match[0].length;
          }
          node.append(
            document.createTextNode(candidate.snippet.slice(position)),
          );
          return node;
        }
        function showSource(captureId, candidateId = "") {
          const load = ++sourceLoadGeneration, owner = caseGeneration;
          sourceCandidateId = candidateId;
          $("review-source-overlay").width = 0;
          const cap = record.captures.find((c) => c.id === captureId);
          if (!cap) {
            sourceId = "";
            $("review-source-image").hidden = true;
            $("review-source-image").removeAttribute("src");
            $("enlarge-source").disabled = true;
            $("review-source-name").textContent = "No source image selected.";
            return;
          }
          sourceId = cap.id;
          const name =
            cap.documentId +
            " · " +
            (cap.documentDate || "date unknown") +
            " · " +
            cap.relation;
          $("review-source-name").textContent = name;
          $("review-source-image").removeAttribute("src");
          $("review-source-image").onload = () => drawHighlights("review-source-overlay", cap, candidateId);
          loadSourceURL(cap, image => {
            if (load === sourceLoadGeneration && owner === caseGeneration && sourceId === cap.id)
              $("review-source-image").src = image;
          }, () => load === sourceLoadGeneration && sourceId === cap.id);
          $("review-source-image").alt = "Source image: " + name;
          $("review-source-image").hidden = false;
          $("enlarge-source").disabled = false;
        }
        function openSource(captureId) {
          const load = ++dialogLoadGeneration, owner = caseGeneration;
          const cap = record.captures.find((c) => c.id === captureId);
          if (!cap) return;
          const navigation = C.sourceNavigation(record, captureId);
          previousSourceId = navigation.previousId;
          nextSourceId = navigation.nextId;
          $("previous-source").disabled = !previousSourceId;
          $("next-source").disabled = !nextSourceId;
          $("source-position").textContent = `Captured view ${navigation.position} of ${navigation.total} for this document/date/episode. This is capture order, not clinical chronology.`;
          $("source-heading").textContent =
            cap.documentId + " · " + (cap.documentDate || "date unknown");
          $("source-overlay").width = 0;
          $("source-image").onload = () => drawHighlights("source-overlay", cap, sourceCandidateId);
          $("source-image").removeAttribute("src");
          if (!$("source-dialog").open) $("source-dialog").showModal();
          loadSourceURL(cap, image => {
            if (load === dialogLoadGeneration && owner === caseGeneration && $("source-dialog").open)
              $("source-image").src = image;
          }, () => load === dialogLoadGeneration && $("source-dialog").open);
          $("source-image").alt = "Original image of " + cap.documentId;
          $("source-text").textContent = cap.text;
        }
        function loadSourceURL(capture, apply, isCurrent = () => true) {
          if (capture.image.startsWith("data:image/")) { if (isCurrent()) apply(capture.image); return; }
          const owner = caseGeneration;
          C.sourceURL(capture.image).then(image => {
            if (owner === caseGeneration && isCurrent()) apply(image);
          }).catch(error => {
            if (owner === caseGeneration && isCurrent()) displayError(error);
          });
        }
        function renderEditor() {
          const view = currentReview().editor, f = view, decision = view.decision;
          const owner = caseGeneration;
          paintEditorState();
          $("field-heading").textContent = view.heading;
          $("episode-context").textContent = view.episodeContext;
          $("decision").value = decision.status;
          $("value").value = decision.value;
          $("code").value = decision.code;
          $("review-note").value = decision.note;
          $("reviewer").value = decision.reviewer;
          $("approve-next").setAttribute("aria-label", `Approve ${f.field} ${f.name} and continue`);
          $("confirm-field").setAttribute("aria-label", `Approve ${f.field} ${f.name}`);
          $("next-field").setAttribute("aria-label", `Defer ${f.field} ${f.name} without approval`);
          $("approve-next").disabled = $("confirm-field").disabled = busy;
          $("value-help").textContent = view.valueHelp;
          $("field-warnings").replaceChildren(...view.warnings.map(warning => el("li", warning)));
          $("field-warnings").hidden = !view.warnings.length;
          $("coding-details").open = view.codeDetails;
          $("candidates").replaceChildren(); $("candidates").scrollTop = 0;
          if (view.interpretation) {
            const interpretation = view.interpretation, finding = interpretation.finding;
            const panel = el("article", undefined, "candidate");
            panel.append(el("h3", "Local model proposal · " + interpretation.model));
            if (interpretation.stale) panel.append(el("p", "Stale: collected text has changed. Run interpretation again before preparing this proposal.", "proposal-conflict"));
            panel.append(el("p", finding.resolved_finding || "Model abstained: insufficient evidence."), el("p", finding.decision_rationale));
            if (finding.updated_running_state) panel.append(el("p", "Provisional running state: " + finding.updated_running_state));
            for (const evidence of finding.evidence) {
              const source = record.captures.find(capture => capture.id === evidence.captureId);
              const quote = el("blockquote", evidence.supporting_snippet);
              const context = el("p", `${source.documentId} · document ${source.documentDate || "date unknown"} · ${source.relation} · ${evidence.temporal_state} · ${evidence.eventDate || "citation date unknown"} (${evidence.dateBasis} date)`);
              const inspect = el("button", "Check model source image"); inspect.type = "button";
              inspect.onclick = () => showSource(evidence.captureId);
              panel.append(context, quote, inspect);
            }
            if (interpretation.canPrepare) {
              const prepare = el("button", "Prepare model finding for review", "use-model-proposal"); prepare.type = "button";
              prepare.onclick = guard(() => {
                if (owner !== caseGeneration) failure("This model proposal belongs to an earlier case view.");
                const result = workflowAction("model_proposal", { field: f.field, target: interpretation.proposalId, requestId: interpretation.requestId, decision: readForm() });
                renderReview(); focusResult(result);
              });
              panel.append(prepare);
            }
            panel.append(el("p", "Unapproved model interpretation. Check each claim against the full images. Use Change for corrections or structured measurements; codes remain manual.", "muted"));
            $("candidates").append(panel);
          }
          const candidateById = new Map(record.candidates.map(candidate => [candidate.id, candidate]));
          const candidates = view.candidates.map(item => candidateById.get(item.candidateId));
          $("proposal-rows").replaceChildren();
          $("proposal-options").hidden = !view.proposals.length;
          for (const proposal of view.proposals) {
            const candidate = candidates.find(item => item.id === proposal.candidateId), value = proposal.value;
            const row = el("div", undefined, "proposal-row");
            const label = el("label");
            const option = document.createElement("input");
            option.type = "radio";
            option.name = "field-proposal";
            option.className = "proposal-option";
            option.value = value;
            option.dataset.candidateId = candidate.id;
            option.setAttribute("aria-label", `${value} for ${f.field} ${f.name}: ${candidate.documentId}, ${candidate.documentDate || "date unknown"}, ${candidate.relation}`);
            option.setAttribute("aria-describedby", "source-name-" + candidate.id + " quote-" + candidate.id);
            label.append(option, el("span", value));
            const context = el("p", `${candidate.documentId} · ${candidate.documentDate || "date unknown"} · ${candidate.relation}`, "muted");
            const inspect = el("button", "Check linked source", "proposal-source");
            inspect.type = "button";
            inspect.setAttribute("aria-label", `Check source for ${value}: ${candidate.documentId}, ${candidate.documentDate || "date unknown"}, ${candidate.relation}`);
            inspect.onclick = () => showSource(candidate.captureIds[0], candidate.id);
            option.onchange = () => {
              if (!option.checked) return;
              try {
                workflowAction("proposal", { candidateId: candidate.id, value, decision: readForm() });
                renderReview();
                const optionNow = [...document.querySelectorAll(".proposal-option")].find(item => item.value === value && item.dataset.candidateId === candidate.id);
                optionNow?.focus();
                showSource(candidate.captureIds[0], candidate.id);
              } catch (error) { displayError(error); }
              notice("Proposal selected. Check its source, then Approve this field or Defer. No approval has been recorded.");
            };
            row.append(label, context, inspect);
            $("proposal-rows").append(row);
          }
          if (view.conflicting) {
            $("proposal-rows").prepend(el("p", "Different values are supported by the captured passages. Check their dates and context, then choose the appropriate value or Change the decision.", "proposal-conflict"));
          }
          if (!candidates.length)
            $("candidates").append(
              el(
                "p",
                "No matching passage found. You can attach a source manually below or mark the field Unknown.",
                "muted",
              ),
            );
          for (const c of candidates) {
            const box = el("article", undefined, "candidate"),
              heading = el(
                "p",
                c.documentId + " · " + (c.documentDate || "date unknown"),
                "source-label",
              );
            heading.id = "source-name-" + c.id;
            const quote = highlightedQuote(c);
            quote.id = "quote-" + c.id;
            const label = el("label"),
              check = document.createElement("input");
            check.type = "checkbox";
            check.className = "evidence-checkbox";
            check.value = c.id;
            check.checked = decision.evidence.includes(c.id);
            check.setAttribute("aria-describedby", heading.id + " " + quote.id);
            label.append(check, document.createTextNode("Use this passage"));
            check.onchange = () => {
              clearErrors();
              showSource(c.captureIds[0], c.id);
              retainForm();
            };
            box.append(heading, label, quote);
            if (view.candidates.find(item => item.candidateId === c.id).sourceWording) {
              const actions = el("div", undefined, "source-wording-actions");
              const feedback = el("p", "", "source-wording-feedback muted");
              feedback.id = "source-wording-feedback-" + c.id;
              feedback.setAttribute("role", "status");
              const full = el("button", "Use source wording", "use-source-wording");
              full.type = "button";
              full.dataset.candidateId = c.id;
              full.setAttribute("aria-label", `Use full source wording for ${f.field} ${f.name}: ${c.documentId}`);
              full.setAttribute("aria-describedby", quote.id);
              full.onclick = () => prepareSourceWording(c, null, feedback, owner);
              const selectedText = el("button", "Use selected text", "use-selected-wording");
              selectedText.type = "button";
              selectedText.dataset.candidateId = c.id;
              selectedText.setAttribute("aria-label", `Use selected source text for ${f.field} ${f.name}: ${c.documentId}`);
              selectedText.setAttribute("aria-describedby", quote.id + " " + feedback.id);
              let pointerSelection = null;
              selectedText.onpointerdown = event => {
                pointerSelection = null;
                if (event.button !== 0) return;
                try { pointerSelection = { range: selectionWithinQuote(quote) }; }
                catch (error) { pointerSelection = { error }; }
              };
              selectedText.onpointercancel = () => { pointerSelection = null; };
              selectedText.onclick = event => {
                const captured = event.detail > 0 ? pointerSelection : null;
                pointerSelection = null;
                try {
                  if (captured?.error) throw captured.error;
                  const range = captured?.range || selectionWithinQuote(quote);
                  prepareSourceWording(c, range, feedback, owner);
                } catch (error) {
                  feedback.textContent = error.message + " Use source wording to keep the full passage and its qualifiers.";
                  notice(feedback.textContent);
                }
              };
              actions.append(full, selectedText);
              box.append(actions, feedback);
            }
            c.captureIds.forEach((captureId, index) => {
              const viewButton = el("button", c.captureIds.length > 1
                ? `Show source image ${index + 1}/${c.captureIds.length}` : "Show source image");
              viewButton.setAttribute("aria-label", `Show source image ${index + 1}: ${c.documentId} for ${f.name}`);
              viewButton.onclick = () => showSource(captureId, c.id);
              box.append(viewButton);
            });
            if (c.hints.length) {
              const details = el("details");
              details.append(
                el("summary", "Provisional coding hints"),
                el("p", c.hints.join(" | "), "hint"),
              );
              if (c.notes.length)
                details.append(el("p", c.notes.join("\n"), "muted"));
              box.append(details);
            }
            const tags = el("div", undefined, "tags");
            for (const flag of c.flags.filter(
              (v) => v !== "Dictionary mappings require review",
            ))
              tags.append(el("span", flag, "tag"));
            box.append(tags);
            $("candidates").append(box);
          }
          showSource(view.sourceId, view.sourceCandidateId);
          $("manual-capture").replaceChildren();
          for (const cap of record.captures) {
            const option = el(
              "option",
              cap.documentId + " · " + (cap.documentDate || "date unknown"),
            );
            option.value = cap.id;
            $("manual-capture").append(option);
          }
          $("manual-quote").value = "";
          updateManualText();
          renderFieldState();
          updateProposalSummary();
        }
        function selectField(fieldId, focus = true) {
          try {
            const result = workflowAction("select", { field: fieldId });
            clearErrors(); renderTable(); renderEditor();
            if (focus) focusResult(result);
          } catch (error) { displayError(error); }
        }
        function renderReview() {
          currentReview(); renderTable(); renderEditor();
        }
        function updateManualText() {
          const cap = record?.captures.find(
            (c) => c.id === $("manual-capture").value,
          );
          $("manual-source-text").value = cap?.text || "";
        }
        function clearPending() {
          imageGeneration++;
          preparingImage = false;
          pendingImage = "";
          $("pending-image").removeAttribute("src");
          $("pending-image").hidden = true;
          $("image-placeholder").hidden = false;
          $("crop-options").hidden = true;
          $("same-patient").checked = false;
          $("image-file").value = "";
          $("run-ocr").disabled = true;
          if (stream) $("image-options").open = false;
          if (stream && region && record) prepareSharedDocument();
          syncSession();
        }
        async function decodeImage(src) {
          const image = new Image();
          image.src = src;
          await image.decode();
          if (image.naturalWidth * image.naturalHeight > 20000000)
            failure(
              "Use a screenshot smaller than 20 million pixels.",
              "image-file",
            );
          return image;
        }
        async function setPending(source) {
          const generation = ++imageGeneration;
          const isCurrent = () => generation === imageGeneration && record !== null;
          preparingImage = true;
          $("image-options").open = true;
          $("same-patient").checked = false;
          $("region-confirm").checked = false;
          $("source-details").open = true;
          $("ocr-status").textContent = "Preparing image preview…";
          syncSession();
          try {
            const src = typeof source === "function" ? await source() : source;
            if (!isCurrent()) return false;
            const image = await decodeImage(src);
            if (!isCurrent()) return false;
            clearOCRFeedback();
            pendingImage = src;
            $("pending-image").src = src;
            $("pending-image").hidden = false;
            $("image-placeholder").hidden = true;
            $("crop-options").hidden = false;
            $("crop-x").value = 0;
            $("crop-y").value = 0;
            $("crop-w").value = image.naturalWidth;
            $("crop-h").value = image.naturalHeight;
            $("same-patient").checked = false;
            $("ocr-status").textContent =
              "Image ready. Check its document details, then read it locally.";
            return true;
          } catch (error) {
            if (isCurrent()) throw error;
            return false;
          } finally {
            if (isCurrent()) preparingImage = false;
            syncSession();
          }
        }
        async function loadImage(file) {
          requireCase();
          if (busy || session.state.mode === "reading" || session.state.pending)
            failure("Pause collection and wait for pending screenshots before choosing an image.");
          if (
            !["image/png", "image/jpeg", "image/webp"].includes(file.type) ||
            file.size > 10000000
          )
            failure(
              "Choose a PNG, JPEG or WebP image under 10 MB.",
              "image-file",
            );
          showStep("capture", false);
          await setPending(() => new Promise((resolve, reject) => {
            const reader = new FileReader();
            reader.onload = () => resolve(reader.result);
            reader.onerror = () => reject(Error("Cannot read this image."));
            reader.readAsDataURL(file);
          }));
        }
        const ocrPool = new LightenOCR.WorkerPool({
          create: isCurrent => {
            const url = URL.createObjectURL(new Blob([A.workerSource],{type:"text/javascript"}));
            try {
              return {ready:Tesseract.createWorker("eng",1,{
                workerPath:url,workerBlobURL:false,cacheMethod:"none",
                corePath:"embedded-core.js",langPath:"embedded://tessdata",
                logger:m => { if(isCurrent()) {
                  $("ocr-status").textContent=m.status;
                  $("ocr-progress").value=m.progress||0;
                }},
              }),dispose:()=>URL.revokeObjectURL(url)};
            } catch(error) { URL.revokeObjectURL(url);throw error; }
          },
        });
        const stopWorker = () => ocrPool.stop();
        function releaseStream(value) {
          if (value) for (const track of value.getTracks()) track.stop();
        }
        function stopSharing() {
          sharingGeneration++;
          sharingPending = false;
          session.stop("Window sharing stopped.");
          clearTimeout(sampleTimer); sampleTimer = null;
          clearTimeout(previewTimer); previewTimer = null; previewInterrupted = false;
          region = null; previewFrame = null;
          $("region-controls").hidden = true;
          $("region-confirm").checked = false;
          $("region-crop").width = 0; $("region-crop").hidden = true;
          $("live-preview-status").textContent = "Window sharing stopped.";
          $("source-details").open = true;
          const previous = stream;
          stream = null;
          $("screen-video").srcObject = null;
          releaseStream(previous);
          $("snapshot").disabled = true;
          $("stop-sharing").disabled = true;
          $("sharing-status").textContent =
            record?.captures.length
              ? "Window sharing stopped. Choose Continue to review to check your collected evidence, or add another screenshot."
              : "Window sharing stopped. You can still paste or choose screenshots.";
          syncSession();
          renderLiveEvidence();
        }
        async function clearCase() {
          if (closingCase) return;
          closingCase = true;
          setBusy(true);
          try {
            caseGeneration++;
            sourceLoadGeneration++; dialogLoadGeneration++; captureListLimit = 50;
            workflowState = C.workflowNew(); reviewView = viewRecord = null;
            formProblem = false;
            stopSharing();
            await stopWorker();
            await C.closeSourceFile();
            record = null;
            C.reset();
            clearOCRFeedback();
            selected = "";
            sourceId = "";
            revision = 0;
            acknowledgedRevision = -1;
            downloadedRevision = -1;
            clearPending();
            $("source-dialog").close();
            $("source-image").onload = null;
            $("source-image").removeAttribute("src");
            $("source-overlay").width = 0;
            $("review-source-overlay").width = 0;
            $("review-source-image").onload = null;
            sourceCandidateId = "";
            previousSourceId = nextSourceId = "";
            $("source-text").textContent = "";
            $("review-source-image").removeAttribute("src");
            $("manual-source-text").value = "";
            $("manual-quote").value = "";
            $("manual-capture").replaceChildren();
            $("source-heading").textContent = "";
            $("review-source-name").textContent = "";
            $("field-heading").textContent = "Select a field";
            $("episode-context").textContent = "";
            for (const key of ["value", "code", "review-note", "reviewer"])
              $(key).value = "";
            $("decision").value = "unreviewed";
            $("record-rows").replaceChildren();
            $("candidates").replaceChildren();
            $("field-navigation").open = false;
            $("field-filter").value = "all";
            $("interpretation-synthetic").checked = false;
            $("interpretation-import").value = "";
            $("document-id").value = "";
            $("document-date").value = "";
            $("relation").value = "unknown";
            $("reference").value = "";
            $("region-preview").width = 0;
            $("region-crop").width = 0;
            $("procedure-date").value = "";
            $("download-ack-row").hidden = true;
            $("download-ack").checked = false;
            $("ocr-status").textContent =
              "Choose or paste a screenshot to begin.";
            renderCase();
            showStep("open");
          } finally {
            closingCase = false;
            setBusy(false);
          }
        }
        function download(name, data, type) {
          const previous = document.activeElement,
            url = URL.createObjectURL(new Blob([data], { type })),
            link = document.createElement("a");
          link.href = url;
          link.download = name;
          document.body.append(link);
          link.click();
          link.remove();
          if (previous instanceof HTMLElement)
            previous.focus({ preventScroll: true });
          setTimeout(() => URL.revokeObjectURL(url), 3000);
        }
        function filename() {
          return (
            record.reference.replace(/[^a-zA-Z0-9_-]/g, "_").slice(0, 70) ||
            "case"
          );
        }
        function renderCapacity() {
          if (!record) {
            $("case-capacity").textContent = "";
            $("collection-gaps").hidden = true;
            return;
          }
          const stats = C.caseStats(record);
          const sources = C.sourceStats();
          $("case-capacity").textContent = `${stats.captures}/${stats.maxCaptures} captured views · ${sources.uniqueImages} unique images · ` +
            (sources.fileBacked ? `${(sources.bufferedBytes / 1000000).toFixed(1)} MB pending image data · ${(sources.fileBytes / 1000000).toFixed(1)} MB local file · ${(stats.metadataBytes / 1000000).toFixed(1)}/20 MB OCR metadata` : `${(stats.bytes / 1000000).toFixed(1)}/160 MB saved-case budget`) +
            " · visible views only" + (stats.captures >= stats.maxCaptures * 0.875 || stats.bytes >= stats.maxBytes * 0.875 ||
              (sources.fileBacked && stats.metadataBytes >= stats.maxMetadataBytes * 0.875) ? " — approaching the limit; save your work soon." : "");
          $("evidence-file-status").textContent = sources.fileBacked
            ? sources.readOnly ? "Evidence file open for review. Choose a writable copy before collecting more views."
              : sources.writeBlocked ? "Evidence file needs recovery. Pending sources stay in this page. Choose a writable file before continuing or closing."
              : "Local evidence file enabled. Older images reload from the file; Save case commits the latest evidence and edits. Unsaved work can still be lost."
            : "Memory-only collection is limited to 80 captured views. No evidence file has been enabled.";
          const gaps = record.history.filter(h => h.action === "collection_gap");
          $("collection-gaps").hidden = !gaps.length;
          $("gap-list").replaceChildren(...gaps.map(h => el("li", `${h.at} · ${h.documentId || "document unspecified"} · ${h.reason}`)));
        }
        function syncSession() {
          const storage = C.sourceStats();
          const view = C.workflowControls({
            session: session.state, hasCase: !!record, busy, formProblem,
            hasStream: !!stream, sharingPending, hasRegion: !!region, previewInterrupted,
            confirmed: $("region-confirm").checked, preparingImage, pendingImage: !!pendingImage,
            writeBlocked: storage.writeBlocked, fileBacked: storage.fileBacked,
            reviewRequested: workflowState.reviewRequested,
          });
          for (const control of view.controls) $(control.id).disabled = control.disabled;
          $("run-ocr").hidden = view.runOCRHidden;
          $("manual-case-check").hidden = view.manualCheckHidden;
          $("save-session").textContent = view.saveLabel;
          $("go-review-bottom").textContent = view.reviewLabel + (workflowState.reviewRequested ? "" : " →");
          $("review-action").textContent = view.reviewLabel;
          if ($("reading-status").textContent !== view.readingStatus) $("reading-status").textContent = view.readingStatus;
          $("reading-status").classList.toggle("interrupted", view.interrupted);
          if (view.sample && sampleTimer === null && !sampling) sampleTimer = setTimeout(sampleView, 500);
          if (!view.sample) { clearTimeout(sampleTimer); sampleTimer = null; }
          syncLivePreview();
          finishRequestedReview();
        }
        function documentMetadata(shared = false) {
          requireCase();
          const documentId = $("document-id").value.trim();
          if (!documentId) failure("Enter a document name.", "document-id");
          const confirmation = shared ? "region-confirm" : "same-patient";
          if (!$(confirmation).checked) failure("Confirm that this view belongs to the open case.", confirmation);
          return {documentId, documentDate:$("document-date").value, relation:$("relation").value,
            samePatient:true, caseId:record.id};
        }
        async function readCapture(input, context) {
          const started = performance.now(), generation = caseGeneration;
          if (!input.width || input.width * input.height > 2100000)
            failure("Crop the screenshot to at most 2.1 million pixels before reading.", "crop-w");
          setBusy(true);
          try {
            const result = await ocrPool.recognize(input.image,{signal:context.signal});
            if (!context.isCurrent() || generation !== caseGeneration || !record || input.caseId !== record.id) return;
            if (!result.data.text.trim()) {
              clearOCRFeedback();
              if (context.automatic) {
                record = C.recordCollectionEvent(record, "gap", {documentId:input.documentId,reason:"No readable text in an automatically observed view. Revisit this view if it contained relevant information."});
                changed(); renderCapacity();
                $("ocr-status").textContent = "No readable text in this view. Automatic reading continues.";
                notice("No readable text in this view. Reading continues; the interruption is recorded for review.");
                return;
              }
              failure("Couldn’t read enough text. Try a clearer image or adjust the crop.");
            }
            const capture = { ...input, text: result.data.text, confidence: result.data.confidence,
              words: C.wordsFromOCR(result.data, input.width, input.height) };
            const image = await C.prepareSource(record, input.image, capture);
            if (!context.isCurrent() || generation !== caseGeneration || !record || input.caseId !== record.id) return;
            const added = C.addCapture(record, { ...capture, image }, dictionary);
            record = added.record;
            if (!added.duplicate) changed();
            renderCase();
            showOCRFeedback(added.captureId);
            const related = record.candidates.filter(c => c.captureIds.includes(added.captureId));
            workflowAction("captured", { captureId: added.captureId });
            $("ocr-status").textContent = `Read locally in ${((performance.now() - started) / 1000).toFixed(1)}s. Check the source before confirming values.`;
            notice(added.duplicate ? "Exact repeat skipped; existing text and evidence retained." :
              related.length ? "Provisional passages collected. Reading continues; choose Continue to review when ready." :
                "Screenshot read and kept. No audit passages were found in this view.");
            return true;
          } catch (error) {
            if (context.isCurrent() && generation === caseGeneration) throw error;
          } finally { setBusy(false); }
        }
        function drawHighlights(canvasId, capture, candidateId) {
          if (!record || !record.captures.some(c => c.id === capture.id)) return;
          const sourceImage = $(canvasId === "source-overlay" ? "source-image" : "review-source-image");
          if (sourceImage.naturalWidth !== capture.width || sourceImage.naturalHeight !== capture.height) {
            $(canvasId).width = 0;
            if (canvasId === "review-source-overlay")
              $("highlight-status").textContent = "Image dimensions do not match the saved OCR coordinates. Check the image manually.";
            return;
          }
          const canvas = $(canvasId), boxes = C.evidenceBoxes(record, candidateId, capture.id);
          canvas.width = capture.width; canvas.height = capture.height;
          const context = canvas.getContext("2d");
          context.clearRect(0,0,canvas.width,canvas.height);
          context.fillStyle = "rgba(255, 208, 52, 0.22)";
          context.strokeStyle = "#096b62"; context.lineWidth = 2;
          for (const b of boxes) {
            context.fillRect(b.x0,b.y0,b.x1-b.x0,b.y1-b.y0);
            context.strokeRect(b.x0,b.y0,b.x1-b.x0,b.y1-b.y0);
          }
          if (canvasId === "review-source-overlay")
            $("highlight-status").textContent = boxes.length
              ? "Approximate OCR word locations highlighted. Check the original image."
              : "No reliable coordinates for this passage. Compare its text with the original image.";
        }
        function prepareSharedDocument() {
          $("document-id").value = C.nextDocumentName(record);
          $("document-date").value = "";
          $("relation").value = "unknown";
          $("same-patient").checked = false;
          $("region-confirm").checked = false;
          $("source-details").open = false;
          $("ocr-status").textContent = "Ready to read this view as you scroll.";
        }
        function syncLivePreview() {
          const active = !!stream && !!region && step === "capture" && !document.hidden && !previewInterrupted;
          if (!active) { clearTimeout(previewTimer); previewTimer = null; return; }
          if (previewTimer === null) {
            const generation = sharingGeneration;
            previewTimer = setTimeout(() => paintLivePreview(generation), 200);
          }
        }
        function paintLivePreview(generation) {
          if (generation !== sharingGeneration) return;
          previewTimer = null;
          if (!stream || !region || step !== "capture" || document.hidden || previewInterrupted) return;
          try {
            drawSharedView($("region-crop"));
            const message = session.state.mode === "reading"
              ? "Live preview · Reading automatically. Extracted passages can lag behind this view and still need your approval."
              : session.state.mode === "paused"
                ? "Live preview only · Reading is paused."
                : "Live preview only · Start automatic reading to collect provisional evidence.";
            if ($("live-preview-status").textContent !== message) $("live-preview-status").textContent = message;
          } catch (error) {
            previewInterrupted = true;
            $("region-confirm").checked = false;
            $("region-crop").hidden = true;
            $("live-preview-status").textContent = "Preview interrupted. Use Change document to check the shared view again.";
            if (session.state.mode === "reading") session.pause(error.message, true);
            displayError(error);
            syncSession();
          }
          syncLivePreview();
        }
        function previewRegion() {
          const video = $("screen-video");
          if (!stream || !video.videoWidth) failure("The shared window is not ready. Try refreshing the preview.");
          if (video.videoWidth * video.videoHeight > 20000000)
            failure("The shared window is too large to preview safely. Share a smaller window or use image input.");
          if (session.state.mode === "reading" || session.state.processing || session.state.pending)
            failure("Pause collection and wait before changing its document area.");
          const previous = region;
          const canvas = $("region-preview");
          canvas.width = video.videoWidth; canvas.height = video.videoHeight;
          canvas.getContext("2d").drawImage(video,0,0);
          previewFrame = canvas.getContext("2d").getImageData(0,0,canvas.width,canvas.height);
          region = null;
          $("region-controls").hidden = false;
          $("region-crop").hidden = true;
          $("region-confirm").checked = false;
          const reuse = previous && previous.frameWidth === canvas.width && previous.frameHeight === canvas.height;
          $("region-x").value = reuse ? previous.x : 0; $("region-y").value = reuse ? previous.y : 0;
          $("region-w").value = reuse ? previous.w : canvas.width; $("region-h").value = reuse ? previous.h : canvas.height;
          setRegion();
        }
        function setRegion() {
          if (!previewFrame) failure("Refresh the window preview first.");
          const [x,y,w,h] = ["region-x","region-y","region-w","region-h"].map(k => Number($(k).value));
          try { C.validateCrop({x,y,w,h}, previewFrame.width, previewFrame.height); }
          catch (error) { failure(error.message, "region-w"); }
          const size = C.captureDimensions(w, h);
          region = {x,y,w,h,outputWidth:size.width,outputHeight:size.height,frameWidth:previewFrame.width,frameHeight:previewFrame.height};
          const canvas = $("region-preview"), ctx = canvas.getContext("2d");
          ctx.putImageData(previewFrame,0,0);
          const crop = $("region-crop"); crop.width = size.width; crop.height = size.height;
          crop.getContext("2d").drawImage(canvas,x,y,w,h,0,0,size.width,size.height);
          ctx.strokeStyle = "#096b62"; ctx.lineWidth = 4; ctx.strokeRect(x,y,w,h);
          $("region-quality").textContent = size.resized
            ? `This view is reduced to ${size.width} × ${size.height} pixels. Check that the text is readable; enlarge the document text or select a smaller area if needed.`
            : "Check the proposed view. Adjust the area to exclude banners or navigation if needed.";
          crop.hidden = false; $("region-confirm").checked = false;
          previewInterrupted = false;
          syncSession();
        }
        function drawSharedView(canvas) {
          const video = $("screen-video");
          if (!stream || !region || !video.videoWidth) failure("Select the shared document area first.");
          if (video.videoWidth !== region.frameWidth || video.videoHeight !== region.frameHeight) {
            region = null; session.pause("The shared window size changed. Select and confirm its document area again.",true);
            session.stop("Document area needs a new selection.");
            failure("Window dimensions changed. Choose Change document to check the new view.");
          }
          if (canvas.width !== region.outputWidth) canvas.width = region.outputWidth;
          if (canvas.height !== region.outputHeight) canvas.height = region.outputHeight;
          canvas.getContext("2d").drawImage(video,region.x,region.y,region.w,region.h,0,0,canvas.width,canvas.height);
          canvas.hidden = false;
          return canvas;
        }
        function croppedFrame() { return drawSharedView(document.createElement("canvas")); }
        function snapshotOf(canvas) {
          return {image:canvas.toDataURL("image/png"),width:canvas.width,height:canvas.height,capturedAt:new Date().toISOString()};
        }
        async function sampleView() {
          sampleTimer = null;
          if (session.state.mode !== "reading" || sampling) return;
          sampling = true;
          const generation = session.generation;
          try {
            const canvas = croppedFrame(), pixels = canvas.getContext("2d").getImageData(0,0,canvas.width,canvas.height).data;
            // Hash all pixels; downsampled novelty tests can miss a changed number or negation.
            const digest = await crypto.subtle.digest("SHA-256",pixels);
            if (generation !== session.generation || session.state.mode !== "reading") return;
            const signature = `${canvas.width}x${canvas.height}:` + [...new Uint8Array(digest)].map(n => n.toString(16).padStart(2,"0")).join("");
            session.observe(signature,() => snapshotOf(canvas));
          } catch (error) { session.pause(error.message,true); displayError(error); }
          finally { sampling = false; syncSession(); }
        }
        $("preview-region").onclick = guard(previewRegion);
        $("inspect-ocr").onclick = guard(() => {
          requireCase();
          if (!record.captures.some(c => c.id === feedbackCaptureId)) return;
          sourceCandidateId = "";
          openSource(feedbackCaptureId);
        });
        $("set-region").onclick = guard(setRegion);
        $("region-confirm").onchange = syncSession;
        for (const name of ["region-x","region-y","region-w","region-h"]) {
          $(name).oninput = () => {
            region = null; $("region-confirm").checked = false;
            $("region-crop").hidden = true; syncSession();
          };
        }
        for (const name of ["document-id","document-date","relation"])
          $(name).addEventListener("input", () => { $("region-confirm").checked = false; });
        let drag = null;
        const previewPoint = event => {
          const canvas = $("region-preview"), rect = canvas.getBoundingClientRect();
          return {x:Math.max(0,Math.min(canvas.width,Math.round((event.clientX-rect.left)*canvas.width/rect.width))),
            y:Math.max(0,Math.min(canvas.height,Math.round((event.clientY-rect.top)*canvas.height/rect.height)))};
        };
        $("region-preview").onpointerdown = event => {
          if (!previewFrame || session.state.mode === "reading" || session.state.mode === "paused" || busy) return;
          drag = previewPoint(event); $("region-preview").setPointerCapture(event.pointerId);
        };
        $("region-preview").onpointerup = guard(event => {
          if (!drag) return;
          const end = previewPoint(event), start = drag; drag = null;
          $("region-x").value = Math.min(start.x,end.x); $("region-y").value = Math.min(start.y,end.y);
          $("region-w").value = Math.abs(start.x-end.x); $("region-h").value = Math.abs(start.y-end.y);
          setRegion();
        });
        $("region-preview").onpointercancel = () => { drag = null; };
        $("start-session").onclick = guard(() => {
          if (previewInterrupted) failure("Check the shared view again before starting.");
          if (preparingImage) failure("Wait for the image preview or discard the waiting image.");
          if (pendingImage) failure("Read or discard the waiting image before starting automatic collection.", "discard-pending");
          if (!region || !$("region-confirm").checked) failure("Check and confirm the selected document area.","region-confirm");
          session.start(documentMetadata(true));
          clearOCRFeedback();
        });
        $("pause-session").onclick = () => session.pause();
        $("resume-session").onclick = guard(() => {
          if (previewInterrupted) failure("Refresh and check the shared view before resuming.");
          if (!region || !$("region-confirm").checked) failure("Confirm the document area again.");
          croppedFrame(); session.resume();
        });
        $("capture-now").onclick = guard(() => session.submit(snapshotOf(croppedFrame())));
        $("change-document").onclick = guard(() => {
          session.pause("Changing document.");
          if (busy || session.state.processing || session.state.pending) failure("Wait for pending screenshots, then choose Change document again.");
          session.stop("Document changed; confirm new details before starting.");
          clearOCRFeedback();
          record = C.recordCollectionEvent(record,"document_changed",{documentId:$("document-id").value.trim()}); changed();
          prepareSharedDocument();
          previewRegion(); $("region-confirm").focus(); syncSession();
        });
        document.addEventListener("visibilitychange",() => {
          if (document.hidden && session.state.mode === "reading") session.pause("The companion window was hidden. Revisit views read during this interruption.",true);
          syncSession();
        });
        addEventListener("pagehide",() => { stopSharing(); void stopWorker(); void C.closeSourceFile(); });
        $("synthetic-example").onclick = guard(async () => {
          requireCase();
          const canvas = document.createElement("canvas"); canvas.width=1200; canvas.height=720;
          const ctx=canvas.getContext("2d"); ctx.fillStyle="#fff";ctx.fillRect(0,0,1200,720);
          ctx.fillStyle="#17313e";ctx.font="28px sans-serif";
          ["FICTIONAL TRAINING RECORD — NO REAL PATIENT DATA", "Operation note — 29 April 2025", "Synthetic case A — target procedure: pulmonary valve replacement", "Weight: 64.2 kg. Height: 172 cm.", "Previous pulmonary valve replacement in 2019.", "A 25 mm pulmonary valve was implanted.", "No coronary compression. No evidence of vessel perforation.", "Possible infection is under review; it is not confirmed.", "Follow-up imaging is planned; it has not been performed."].forEach((line,i)=>ctx.fillText(line,40,65+i*65));
          if (!await setPending(canvas.toDataURL("image/png"))) return;
          $("document-id").value="Fictional operation note";$("document-date").value="2025-04-29";$("relation").value="procedure";
          notice("Fictional image ready. Confirm it belongs to this synthetic case, then read locally.");
        });

        $("case-form").onsubmit = guard(async (event) => {
          event.preventDefault();
          if (record || busy) return;
          clearErrors();
          record = C.newCase(
            dictionary,
            $("reference").value,
            $("procedure-date").value,
          );
          workflowAction("reset");
          $("source-details").open = false;
          changed();
          renderCase();
          showStep("capture");
          notice(
            "Case open. Add a screenshot; all processing happens locally in this browser.",
          );
        });
        $("restore").onchange = guard(async (event) => {
          const file = event.target.files[0];
          if (!file) return;
          if (busy) return;
          if (record) failure("Close the current case before opening another.");
          setBusy(true);
          try {
            const archived = file.name?.endsWith(".lighten.evidence") ||
              (file.slice && (await file.slice(0, 64).text()).startsWith('{"schema":"lighten-evidence/1"'));
            if (!archived && file.size > 180000000) failure("Case file exceeds 180 MB.", "restore");
            let restored;
            try {
              restored = archived ? await C.openSourceFile(file, { onProgress: (done, total) => {
                $("ocr-status").textContent = `Checking saved source images: ${done}/${total}.`;
                $("ocr-progress").value = done / total;
              } }) : C.restoreJSON(await file.text(), dictionary);
              // Decode sequentially and release each temporary image. No imported
              // confirmation or export is available until all sources pass.
              for (const capture of archived ? [] : restored.captures) {
                const image = new Image();
                try {
                  image.src = capture.image;
                  await image.decode();
                  if (image.naturalWidth !== capture.width || image.naturalHeight !== capture.height)
                    throw Error("Image dimensions differ from the saved OCR source.");
                } catch {
                  failure("Source image for “" + capture.documentId + "” is unreadable or its dimensions do not match the saved OCR source. Open an intact case file.", "restore");
                } finally { image.removeAttribute("src"); }
              }
            } catch (error) {
              C.reset();
              throw error;
            }
            record = restored;
            clearOCRFeedback();
            if (record.captures.length) showOCRFeedback(record.captures.at(-1).id);
            workflowAction("restore");
            revision = 1;
            acknowledgedRevision = -1;
            renderCase();
          } finally {
            $("restore").value = "";
            setBusy(false);
          }
          showStep("review");
          notice(
            "Case reopened with source images, confirmed values and unfinished edits.",
          );
        });
        $("image-file").onchange = guard(async (event) => {
          if (event.target.files[0]) await loadImage(event.target.files[0]);
        });
        document.addEventListener(
          "paste",
          guard(async (event) => {
            const item = [...event.clipboardData.items].find((v) =>
              v.type.startsWith("image/"),
            );
            if (item) {
              event.preventDefault();
              await loadImage(item.getAsFile());
            }
          }),
        );
        $("apply-crop").onclick = guard(async () => {
          if (!pendingImage) failure("Choose an image first.", "image-file");
          const source = pendingImage;
          const [x, y, w, h] = ["crop-x", "crop-y", "crop-w", "crop-h"].map(key => Number($(key).value));
          await setPending(async () => {
            const image = await decodeImage(source);
            try { C.validateCrop({x,y,w,h}, image.naturalWidth, image.naturalHeight); }
            catch (error) { failure(error.message, "crop-w"); }
            const canvas = document.createElement("canvas");
            canvas.width = w;
            canvas.height = h;
            canvas.getContext("2d").drawImage(image, x, y, w, h, 0, 0, w, h);
            return canvas.toDataURL("image/png");
          });
        });
        $("discard-pending").onclick = guard(() => {
          if (busy || session.state.processing || session.state.pending || session.state.mode === "reading")
            failure("Pause collection and wait for pending screenshots before discarding an image.");
          clearPending();
          clearErrors();
          $("ocr-status").textContent = "Waiting image discarded. Choose an image or start a reading session.";
          notice("Waiting image discarded. Captured evidence and review edits have been kept.");
        });
        $("capture-form").onsubmit = guard(async (event) => {
          event.preventDefault();
          requireCase();
          if (busy) return;
          if (preparingImage) failure("Wait for the image preview or discard the waiting image.");
          clearErrors();
          if (!pendingImage)
            failure("Choose or paste a screenshot first.", "image-file");
          if (!$("document-id").value.trim())
            failure("Enter a document name.", "document-id");
          if (!$("same-patient").checked)
            failure(
              "Check that the screenshot belongs to " + record.reference + ".",
              "same-patient",
            );
          if (session.state.mode === "reading" || session.state.processing || session.state.pending)
            failure("Pause automatic collection and wait for pending screenshots first.");
          const caseRevision = caseGeneration, imageRevision = imageGeneration;
          const source = pendingImage, metadata = documentMetadata();
          const isCurrent = () => caseRevision === caseGeneration && imageRevision === imageGeneration;
          setBusy(true);
          try {
            const image = await decodeImage(source);
            if (!isCurrent()) return;
            await readCapture({ ...metadata, image:source, capturedAt:new Date().toISOString(),
              width:image.naturalWidth,height:image.naturalHeight }, {isCurrent});
            if (!isCurrent()) return;
            clearPending();
            showStep("review");
          } finally { setBusy(false); }
        });
        $("review-form").addEventListener("input", event => {
          // Proposal radios have their own Odin transition on change. Retaining
          // the old form here would uncheck the new radio before that event.
          if (event.target.classList.contains("proposal-option")) return;
          if (record) { clearErrors(); retainForm("edit", event.target.id); }
        });
        $("decision").onchange = () => retainForm("outcome");
        $("change-proposal").onclick = () => {
          const open = $("correction-editor").hidden;
          setCorrectionMode(open);
          if (open) $("value").focus();
        };
        $("change-reviewer").onclick = () => {
          setReviewerEntry(true);
          $("reviewer").focus();
        };
        $("review-form").onsubmit = guard(async (event) => {
          event.preventDefault();
          requireCase();
          const decision = readForm();
          workflowAction("approval_check", { decision });
          clearErrors();
          const owner = caseGeneration, fieldId = selected, reviewedRecord = record, reviewedState = workflowState;
          if (C.sourceStats().fileBacked) {
            setBusy(true);
            try { await C.verifyEvidence(record, decision.evidence); }
            finally { setBusy(false); }
            if (owner !== caseGeneration || record !== reviewedRecord || selected !== fieldId || workflowState !== reviewedState)
              failure("The case or field changed while checking its sources. Review the current value again.");
          }
          const result = workflowAction("approve", { decision, advance: event.submitter?.id === "approve-next" });
          renderReview(); focusResult(result);
        });
        $("discard-edit").onclick = guard(() => {
          formProblem = false; clearErrors();
          const result = workflowAction("discard");
          renderReview(); syncSession(); focusResult(result);
        });
        $("next-field").onclick = guard(() => {
          const result = workflowAction("defer", { decision: readForm() });
          renderReview(); focusResult(result);
        });
        $("field-filter").onchange = guard(() => {
          workflowAction("filter", { target: $("field-filter").value }); renderTable();
        });
        $("manual-capture").onchange = updateManualText;
        $("view-manual-source").onclick = guard(async () => {
          if (!$("manual-capture").value) failure("Add a screenshot first.");
          showSource($("manual-capture").value);
        });
        $("attach-source").onclick = guard(async () => {
          requireCase();
          const result = workflowAction("attach", { captureId: $("manual-capture").value, quote: $("manual-quote").value });
          renderReview(); focusResult(result);
        });
        $("enlarge-source").onclick = () => {
          if (sourceId) openSource(sourceId);
        };
        $("close-source").onclick = () => { dialogLoadGeneration++; $("source-dialog").close(); };
        $("previous-source").onclick = () => { if (previousSourceId) openSource(previousSourceId); };
        $("next-source").onclick = () => { if (nextSourceId) openSource(nextSourceId); };
        $("interpretation-export").onclick = guard(async () => {
          requireCase();
          workflowAction("interpretation_export");
          clearErrors();
          if (!$("interpretation-synthetic").checked) failure("Confirm that this interpretation uses fictional/synthetic material only.", "interpretation-synthetic");
          const owner = caseGeneration, original = record;
          if (C.sourceStats().fileBacked) {
            setBusy(true);
            try { await C.verifyInterpretationSources(record); }
            finally { setBusy(false); }
          }
          if (owner !== caseGeneration || original !== record) failure("The case changed while checking its sources. Export the current text again.");
          workflowAction("interpretation_export");
          download(filename() + ".lighten.request.json", JSON.stringify(C.interpretationRequest(record)), "application/json");
          notice("Text-only interpretation request downloaded. It contains this case's collected OCR and document context. Use your configured local-server tool, then import its result; no field has been approved.");
        });
        $("interpretation-import").onchange = guard(async event => {
          const file = event.target.files[0];
          if (!file) return;
          try {
            requireCase();
            workflowAction("interpretation_export");
            clearErrors();
            if (!$("interpretation-synthetic").checked) failure("Confirm that this interpretation uses fictional/synthetic material only.", "interpretation-synthetic");
            if (file.size > C.interpretationLimits().resultBytes) failure("Interpretation result exceeds its size limit.", "interpretation-import");
            const owner = caseGeneration, original = record;
            let serialized;
            setBusy(true);
            try { serialized = await file.text(); }
            finally { setBusy(false); }
            if (owner !== caseGeneration || original !== record) failure("The case changed while reading the model result. Import it again against the current case.");
            const result = workflowAction("interpretation_import", { serialized });
            renderReview(); focusResult(result);
          } finally { $("interpretation-import").value = ""; }
        });
        $("save-session").onclick = guard(async () => {
          requireCase();
          if (formProblem) failure("The current edit is not retained. Shorten or discard it before downloading.");
          if (busy)
            failure("Wait for the screenshot to finish before downloading.");
          session.pause("Paused for download.");
          if (session.state.pending || session.state.processing) failure("Wait for pending screenshots before downloading.");
          if (C.sourceStats().fileBacked) {
            const savedRevision = revision;
            setBusy(true);
            try { await C.saveSourceFile(record); }
            finally { setBusy(false); }
            downloadedRevision = acknowledgedRevision = savedRevision;
            renderSaveState(); renderCapacity();
            notice("Evidence file checkpoint saved. Only the explicit field approvals are confirmed; database contents are unchanged.");
            return;
          }
          const serialized = C.serializeJSON(record);
          if (serialized.length > 180000000)
            failure("Case file is too large to reopen.");
          download(
            filename() + ".lighten.json",
            serialized,
            "application/json",
          );
          downloadedRevision = revision;
          $("download-ack-row").hidden = false;
          $("download-ack").checked = false;
          notice(
            "Case download requested, including unfinished edits. Check the file has finished downloading, then tick the confirmation.",
          );
        });
        $("download-ack").onchange = () => {
          acknowledgedRevision =
            $("download-ack").checked && downloadedRevision === revision
              ? revision
              : -1;
          renderSaveState();
        };
        $("export-csv").onclick = guard(async () => {
          requireCase();
          if (busy) return;
          session.pause("Paused for download.");
          workflowAction("export_check");
          if (C.sourceStats().fileBacked) {
            const reviewedRecord = record, owner = caseGeneration, checkedRevision = revision;
            setBusy(true);
            try { await C.verifyEvidence(record, record.fields.filter(f => f.status === "accepted").flatMap(f => f.evidence)); }
            finally { setBusy(false); }
            workflowAction("export_check");
            if (owner !== caseGeneration || record !== reviewedRecord || revision !== checkedRevision)
              failure("The case changed while checking export sources. Review it again.");
          }
          download(
            filename() + ".draft.csv",
            "\ufeff" + C.exportCSV(record),
            "text/csv;charset=utf-8",
          );
          notice(
            "Draft spreadsheet downloaded. Only confirmed values are included. Unconfirmed edits stay in the case file. Import code columns as text to preserve leading zeros.",
          );
        });
        $("more-captures").onclick = () => { captureListLimit += 50; renderCase(); };
        $("choose-evidence-file").onclick = guard(async () => {
          requireCase();
          if (formProblem) failure("Shorten or discard the current edit before choosing an evidence file.");
          if (!window.showSaveFilePicker) failure("Local evidence files are unavailable in this browser or device policy. Memory-only collection remains available.");
          session.pause("Paused to choose a local evidence file.");
          if (busy || session.state.pending || session.state.processing) failure("Wait for accepted reads before choosing an evidence file.");
          const owner = caseGeneration, caseId = record.id;
          setBusy(true);
          try {
            const handle = await window.showSaveFilePicker({ suggestedName: filename() + ".lighten.evidence" });
            if (owner !== caseGeneration || caseId !== record?.id) return;
            const savedRevision = revision;
            const rebound = await C.enableSourceFile(record, handle);
            if (owner !== caseGeneration) return;
            record = { ...record, captures: rebound.captures };
            $("review-source-image").removeAttribute("src"); $("source-image").removeAttribute("src");
            sourceLoadGeneration++; dialogLoadGeneration++;
            downloadedRevision = acknowledgedRevision = savedRevision;
            renderCase();
            notice("Local evidence file enabled explicitly. Captures remain provisional; save the case before closing.");
          } finally { setBusy(false); }
        });
        $("reset").onclick = guard(async () => {
          if (busy) return;
          if (
            (revision !== acknowledgedRevision || pendingImage) &&
            !confirm(
              "Your work may not be saved outside this browser. Download the case file first to keep images and edits. Close and clear this case?",
            )
          )
            return;
          await clearCase();
          notice(
            "Case closed. Open another case or reopen a downloaded case file.",
          );
        });
        $("step-capture").onclick = () => showStep("capture");
        $("step-review").onclick = guard(requestReview);
        $("step-open").onclick = () => showStep("open");
        $("go-review").onclick = guard(requestReview);
        $("go-review-bottom").onclick = guard(requestReview);
        $("add-more").onclick = () => showStep("capture");
        $("share-screen").onclick = guard(async () => {
          requireCase();
          if (!navigator.mediaDevices?.getDisplayMedia)
            failure(
              "This browser cannot share a window here. Paste or choose a screenshot instead.",
            );
          stopSharing();
          const generation = sharingGeneration, owner = caseGeneration, caseId = record.id;
          const isCurrent = () => generation === sharingGeneration && owner === caseGeneration && record?.id === caseId;
          let chosenStream = null;
          sharingPending = true;
          $("sharing-status").textContent = "Choose a window in the browser picker.";
          syncSession();
          try {
            chosenStream = await navigator.mediaDevices.getDisplayMedia({
              video: { frameRate: 5 },
              audio: false,
            });
            if (!isCurrent()) { releaseStream(chosenStream); return; }
            stream = chosenStream;
            const track = stream.getVideoTracks()[0];
            if (!track || track.readyState === "ended") throw Error("The selected stream has ended.");
            track.addEventListener("ended", () => {
              if (isCurrent() && stream === chosenStream) stopSharing();
            });
            $("screen-video").srcObject = stream;
            await $("screen-video").play();
            if (!isCurrent()) return;
            sharingPending = false;
            $("snapshot").disabled = false;
            $("stop-sharing").disabled = false;
            $("sharing-status").textContent =
              "Window ready. Check the proposed view and case, then start reading.";
            previewRegion();
            if (!pendingImage && !preparingImage) prepareSharedDocument();
            renderLiveEvidence();
            syncSession();
          } catch {
            if (!isCurrent()) return;
            stopSharing();
            failure(
              "Window sharing was not started. Paste or choose a screenshot instead.",
            );
          }
        });
        $("snapshot").onclick = guard(async () => {
          if (!stream || busy) return;
          const canvas = croppedFrame();
          await setPending(canvas.toDataURL("image/png"));
        });
        $("stop-sharing").onclick = stopSharing;
        addEventListener("beforeunload", (event) => {
          if (
            record &&
            (revision !== acknowledgedRevision || pendingImage || busy)
          ) {
            event.preventDefault();
            event.returnValue = "";
          }
        });
        $("build-info").textContent =
          "Build " +
          A.build +
          " · Embedded OCR and working dictionary " +
          dictionary.sha256.slice(0, 16) +
          "…";
        renderCase();
        showStep("open", false);
        const compatible =
          typeof WebAssembly === "object" &&
          typeof Worker === "function" &&
          typeof AbortController === "function" &&
          !!globalThis.crypto?.subtle &&
          typeof structuredClone === "function" &&
          !!globalThis.crypto?.randomUUID;
        if (!compatible) {
          $("new-case").disabled = true;
          $("restore").disabled = true;
          displayError(
            Error(
              "This browser is missing a required feature. Use a current browser with JavaScript, WebAssembly and workers permitted.",
            ),
          );
        }
      })();
