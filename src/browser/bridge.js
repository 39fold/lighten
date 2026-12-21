/* Browser/WASM transport only. Domain rules and collection policy live in Odin. */
(function (root) {
  'use strict';
  try {
    const encoder = new TextEncoder(), decoder = new TextDecoder('utf-8', { fatal: true });
    const bytes = Uint8Array.from(atob(LightenAssets.engineWasm), character => character.charCodeAt(0));
    const module = new WebAssembly.Module(bytes);
    let engine, faulted = false, sourceFile = null, pendingFile = null, generation = 0;
    const imageTokens = new Map(), images = new Map(), knownCaptures = new Map();

    function invoke(op, args = {}) {
      if (faulted) throw Error('The local engine stopped. Keep this page open; unsaved work has not been written to disk.');
      const input = encoder.encode(JSON.stringify({ op, ...args, stamp: new Date().toISOString(), seed: root.crypto.randomUUID() }));
      try {
        const address = engine.request_begin(input.length);
        if (!address) throw Error('Engine request is too large.');
        new Uint8Array(engine.memory.buffer, address, input.length).set(input);
        const response = engine.request_run();
        const { result, error } = JSON.parse(decoder.decode(new Uint8Array(engine.memory.buffer, response, engine.response_length())));
        if (error) throw new DomainError(error);
        return result;
      } catch (error) {
        if (error instanceof DomainError) throw Error(error.message);
        faulted = true;
        throw error;
      }
    }
    class DomainError extends Error {}
    function closeSourceFile() {
      generation++;
      const pending = pendingFile;
      pendingFile = null;
      return Promise.all([pending?.abort(), sourceFile?.abort()]);
    }
    function reset() {
      void closeSourceFile();
      sourceFile = null;
      engine = new WebAssembly.Instance(module, {}).exports;
      engine.engine_initialize();
      faulted = false;
      imageTokens.clear(); images.clear(); knownCaptures.clear();
      invoke('initialize', { dictionary: LightenAssets.dictionary });
    }
    function token(image) {
      if (images.has(image)) return image;
      if (!imageTokens.has(image)) {
        if (sourceFile) throw Error('Prepare the source image before adding it to the evidence file.');
        const info = invoke('registerImage', { image });
        imageTokens.set(image, info.id); images.set(info.id, { ...info, image });
      }
      return imageTokens.get(image);
    }
    function wire(record, full = false) {
      return { ...record, captures: record.captures.map(capture =>
        sourceFile && !full && knownCaptures.get(capture.id) === capture ? { id: capture.id }
          : { ...capture, image: token(capture.image) }) };
    }
    function forget(image) {
      const id = images.has(image) ? image : imageTokens.get(image);
      if (id && !faulted) invoke('forgetImage', { id });
      imageTokens.delete(image); images.delete(id);
    }
    function materialize(record, previous) {
      const retained = new Map((previous?.captures || []).map(capture => [capture.id, capture]));
      record.captures = record.captures.map(capture => {
        if (retained.has(capture.id)) return retained.get(capture.id);
        if (!images.has(capture.image)) throw Error('Unknown source image returned by the local engine.');
        if (!sourceFile) capture.image = images.get(capture.image).image;
        else {
          for (const word of capture.words) { Object.freeze(word.bbox); Object.freeze(word); }
          Object.freeze(capture.words); Object.freeze(capture);
          knownCaptures.set(capture.id, capture);
        }
        return capture;
      });
      return record;
    }
    const recordCall = (op, record, args = {}) => materialize(invoke(op, { record: wire(record), ...args }), record);
    const metadata = record => JSON.parse(invoke('serializeJSON', { record: wire(record) }));
    const sourceURL = async id => {
      const entry = images.get(id);
      if (!entry) throw Error('Unknown source image.');
      return sourceFile ? sourceFile.url(id) : entry.image;
    };
    const verifySources = async (record, ids) => {
      const captures = record.captures.filter(c => !ids || ids.has(c.id));
      for (const cap of captures) {
        const id = token(cap.image);
        invoke('validateSource', { id, image: await sourceURL(id) });
      }
    };
    root.LightenCore = {
      reset,
      workspaceControls: host => invoke('workspaceControls', { host }),
      workspaceNew: () => invoke('workspaceNew'),
      workspaceDemo: () => invoke('workspaceDemo'),
      workspaceModels: (status, tags) => invoke('workspaceModels', { status, tags }),
      workspaceCall(op, workspace, args = {}) {
        const result = invoke(op, { workspace: wire(workspace), ...args });
        return result?.schema === 'lighten-workspace/1' ? materialize(result, workspace) : result;
      },
      workspaceAdd(workspace, input) {
        const existing = imageTokens.has(input.image);
        try {
          return materialize(invoke('workspaceAdd', { workspace: wire(workspace), input: { ...input, image: token(input.image) } }), workspace);
        } catch (error) { if (!existing) forget(input.image); throw error; }
      },
      workspaceRestore(saved) {
        const before = new Set(imageTokens.keys());
        let keep = before;
        try {
          const restored = materialize(invoke('workspaceRestore', { workspace: wire(saved, true) }));
          keep = new Set(restored.captures.map(c => c.image));
          return restored;
        } finally {
          for (const image of imageTokens.keys()) if (!keep.has(image)) forget(image);
        }
      },
      workflowNew: () => invoke('workflowNew'),
      workflowControls: host => invoke('workflowControls', { host }),
      workflow(record, state, event, host) {
        const result = invoke('workflow', { record: record ? wire(record) : {}, state, event, host });
        if (result.record) result.record = materialize(result.record, record);
        return result;
      },
      newCase: (dictionary, reference, procedureDate, scope) => materialize(invoke('newCase', { reference, procedureDate, scope })),
      streamDocument: (stream, name) => invoke('streamDocument', {stream, name}),
      scopeView: record => invoke('scopeView', { record: wire(record) }),
      addCapture(record, input) {
        const existing = imageTokens.has(input.image) || images.has(input.image);
        try {
          const result = invoke('addCapture', { record: wire(record), input: { ...input, image: token(input.image) } });
          result.record = result.duplicate ? record : materialize(result.record, record);
          return result;
        } catch (error) {
          if (!existing) forget(input.image);
          throw error;
        }
      },
      reviewField: (record, field, decision) => recordCall('reviewField', record, { field, decision }),
      saveDraft: (record, field, decision) => recordCall('saveDraft', record, { field, decision }),
      prepareSourceWording: (record, field, candidateId, selection = null, reviewer = '') =>
        recordCall('prepareSourceWording', record, { field, candidateId, selection, reviewer }),
      sourceWordingAllowed: (field, candidate) => invoke('sourceWordingAllowed', { field, candidate }),
      sourceWordingNote: () => invoke('sourceWordingNote'),
      attachEvidence(record, field, captureId, quote) {
        const result = invoke('attachEvidence', { record: wire(record), field, captureId, quote });
        result.record = materialize(result.record, record); return result;
      },
      recordCollectionEvent: (record, type, metadata = {}) => recordCall('recordCollectionEvent', record, { type, metadata }),
      restoreJSON(serialized) {
        const record = JSON.parse(serialized);
        if (!Array.isArray(record.captures) || record.captures.some(c => typeof c.image !== 'string' || !c.image.startsWith('data:image/')))
          throw Error('Invalid saved source image.');
        // Transport images individually; never duplicate a complete image-bearing
        // case in WASM memory. Odin still validates the entire restored record.
        const before = new Set(imageTokens.keys());
        try {
          return materialize(invoke('restoreJSON', { serialized: JSON.stringify(wire(record, true)) }));
        } catch (error) {
          for (const image of imageTokens.keys()) if (!before.has(image)) forget(image);
          throw error;
        }
      },
      serializeJSON(record) {
        if (sourceFile) throw Error('Save the local evidence file to retain this case.');
        const wired = wire(record);
        const serialized = invoke('serializeJSON', { record: wired });
        // Preserve Odin's canonical number/string encoding and exact byte count.
        // Its typed Record emits captures before history; replace only those
        // ordered image references, leaving quoted text and history untouched.
        let captureIndex = 0;
        const result = serialized.replace(/"image":"(lighten-image:[0-9]+)"/g, (entry, id) => {
          if (captureIndex === wired.captures.length) return entry;
          if (wired.captures[captureIndex++].image !== id || !images.get(id)?.image)
            throw Error('Saved source image references do not match the case.');
          return '"image":' + JSON.stringify(images.get(id).image);
        });
        if (captureIndex !== wired.captures.length) throw Error('Saved source images are incomplete.');
        return result;
      },
      async prepareSource(record, image, capture = null) {
        if (!sourceFile) return image;
        const owner = sourceFile, epoch = generation;
        if (owner.readOnly || owner.error) throw Error('Choose a writable evidence file before collecting more views.');
        const info = invoke('registerImage', { image });
        const existing = images.has(info.id);
        try {
          // Validate before appending bytes. The caller adds again against its
          // current immutable record after I/O, preserving intervening gap events.
          if (capture) invoke('validateCapture', { record: wire(record), input: { ...capture, image: info.id } });
          if (!existing) {
            const entry = await owner.put(info, image, () => metadata(record));
            if (epoch !== generation || owner !== sourceFile) throw Error('Reading cancelled.');
            images.set(info.id, entry);
          }
        } catch (error) {
          if (!existing && epoch === generation && !images.has(info.id)) invoke('forgetImage', { id: info.id });
          throw error;
        }
        return info.id;
      },
      sourceURL,
      sourceStats() {
        const entries = [...images.values()];
        return { fileBacked: !!sourceFile, readOnly: !!sourceFile?.readOnly, uniqueImages: entries.length,
          writeBlocked: !!sourceFile && (sourceFile.readOnly || !!sourceFile.error || sourceFile.closed),
          bufferedBytes: sourceFile ? sourceFile.bufferedBytes : entries.reduce((n, e) => n + (e.image?.length || 0), 0),
          fileBytes: sourceFile?.position || 0 };
      },
      async enableSourceFile(record, handle) {
        if (pendingFile) throw Error('Wait for the current evidence file to finish opening.');
        const epoch = generation;
        invoke('validateFileMode', { record: wire(record) });
        const candidate = new LightenSources.SourceFile({ handle, caseId: record.id, limits: invoke('sourceLimits'), invoke });
        const saved = metadata(record);
        // Case closure must cancel setup even before the first checkpoint.
        pendingFile = candidate;
        try {
          const previous = sourceFile;
          if (previous && !previous.error && previous.handle &&
            (previous.handle === handle || (handle.isSameEntry && await handle.isSameEntry(previous.handle)))) {
            candidate.ensureOpen();
            await previous.checkpoint(saved);
            if (epoch !== generation) throw Error('Case changed while saving the evidence file.');
            return materialize(saved);
          }
          const existing = await handle.getFile();
          candidate.ensureOpen();
          let reusable = new Map();
          if (existing.size) {
            const manifest = await LightenSources.SourceFile.inspect(existing, invoke, candidate.limits);
            candidate.ensureOpen();
            if (manifest.caseId !== record.id) throw Error('That evidence file belongs to another case. Choose a new empty file.');
            reusable = new Map(manifest.sources.map(entry => [entry.id, entry]));
            candidate.position = candidate.committedBytes = existing.size;
            candidate.expectedModified = existing.lastModified;
          } else await candidate.initialize();
          for (const id of new Set(saved.captures.map(c => c.image))) {
            candidate.ensureOpen();
            const entry = images.get(id);
            const retained = reusable.get(entry.sha256);
            if (retained) {
              const image = new TextDecoder('utf-8', { fatal: true }).decode(await existing.slice(retained.offset, retained.offset + retained.bytes).arrayBuffer());
              candidate.ensureOpen();
              invoke('validateSource', { id, image });
              candidate.entries.set(id, { ...entry, offset: retained.offset, image: null });
            } else await candidate.put(entry, await sourceURL(id), null);
          }
          await candidate.checkpoint(saved);
          if (epoch !== generation) throw Error('Case changed while preparing the evidence file.');
        } catch (error) { await candidate.abort(); throw error; }
        finally { if (pendingFile === candidate) pendingFile = null; }
        const previous = sourceFile;
        sourceFile = candidate;
        images.clear(); for (const [id, entry] of candidate.entries) images.set(id, entry);
        imageTokens.clear(); invoke('setSourceMode', { fileBacked: true });
        knownCaptures.clear();
        const rebound = materialize(invoke('restoreJSON', { serialized: JSON.stringify(saved) }));
        if (previous) await previous.abort();
        if (epoch !== generation) throw Error('Case changed while preparing the evidence file.');
        return rebound;
      },
      async saveSourceFile(record) {
        if (!sourceFile || sourceFile.readOnly) throw Error('Choose a writable local evidence file first.');
        await sourceFile.checkpoint(metadata(record));
      },
      closeSourceFile,
      async openSourceFile(file, { onProgress = () => {} } = {}) {
        const epoch = generation;
        const limits = invoke('sourceLimits');
        const manifest = await LightenSources.SourceFile.inspect(file, invoke, limits);
        const candidate = new LightenSources.SourceFile({ file, caseId: manifest.caseId, limits, invoke });
        const rebound = new Map();
        try {
          let checked = 0;
          for (const entry of manifest.sources) {
            const image = new TextDecoder('utf-8', { fatal: true }).decode(await file.slice(entry.offset, entry.offset + entry.bytes).arrayBuffer());
            if (epoch !== generation) throw Error('Case changed while opening the evidence file.');
            const info = invoke('registerImage', { image });
            if (info.sha256 !== entry.id || info.bytes !== entry.bytes) throw Error('Evidence source checksum does not match.');
            const decoded = new Image();
            try {
              decoded.src = image; await decoded.decode();
              for (const cap of manifest.record.captures.filter(c => c.image === entry.id))
                if (decoded.naturalWidth !== cap.width || decoded.naturalHeight !== cap.height)
                  throw Error('Evidence image dimensions do not match its saved source.');
            } finally { decoded.removeAttribute('src'); }
            const stored = { ...info, offset: entry.offset, image: null };
            candidate.entries.set(info.id, stored); rebound.set(entry.id, info.id);
            onProgress(++checked, manifest.sources.length);
          }
          const saved = { ...manifest.record, captures: manifest.record.captures.map(c => ({ ...c, image: rebound.get(c.image) })) };
          if (epoch !== generation) throw Error('Case changed while opening the evidence file.');
          invoke('setSourceMode', { fileBacked: true });
          const restored = invoke('restoreJSON', { serialized: JSON.stringify(saved) });
          const previous = sourceFile;
          sourceFile = candidate; sourceFile.position = file.size; sourceFile.committedBytes = file.size;
          images.clear(); for (const [id, entry] of candidate.entries) images.set(id, entry);
          imageTokens.clear();
          knownCaptures.clear();
          if (previous) await previous.abort();
          if (epoch !== generation) throw Error('Case changed while opening the evidence file.');
          return materialize(restored);
        } catch (error) { await candidate.abort(); if (epoch === generation) reset(); throw error; }
      },
      verifyEvidence: (record, evidence) => {
        const captureIds = new Set(record.candidates.filter(c => evidence.includes(c.id)).flatMap(c => c.captureIds));
        return verifySources(record, captureIds);
      },
      verifyInterpretationSources: record => verifySources(record),
      exportCSV: record => invoke('exportCSV', { record: wire(record) }),
      caseStats: record => invoke('caseStats', { record: wire(record) }),
      nextDocumentName: record => invoke('nextDocumentName', { record: wire(record) }),
      captureDimensions: (width, height) => invoke('captureDimensions', { width, height }),
      validateCrop: (crop, width, height) => invoke('validateCrop', { crop, width, height }),
      sourceNavigation: (record, captureId) => invoke('sourceNavigation', { record: wire(record), captureId }),
      interpretationRequest: record => invoke('interpretationRequest', { record: wire(record) }),
      interpretationLimits: () => invoke('interpretationLimits'),
      fieldWarnings: (record, field) => invoke('fieldWarnings', { record: wire(record), field }),
      assessCapture: (record, captureId) => invoke('assessCapture', { record: wire(record), captureId }),
      evidenceBoxes: (record, candidateId, captureId) => invoke('evidenceBoxes', { record: wire(record), candidateId, captureId }),
      suggestions: (field, candidate) => invoke('suggestions', { field, candidate }),
      wordsFromOCR: (data, width, height) => invoke('wordsFromOCR', { args: { data, width, height } }),
      extractCandidates: (input, dictionary = LightenAssets.dictionary) => invoke('extractCandidates', { input, dictionary }),
      dictionaryFields: () => invoke('dictionaryFields'),
    };

    // Queue objects and promises stay in their host. Odin decides every transition,
    // queue bound, interruption and generation change.
    class ReadingSession {
      constructor({ process, onState = () => {}, onEvent = () => {}, now = () => performance.now() }) {
        Object.assign(this, { process, onState, onEvent, now, queue: [], inFlight: null, metadata: null });
        this.policy = invoke('sessionNew');
      }
      get generation() { return this.policy.generation; }
      get state() { const { mode, pending, processing, reason, viewStatus } = this.policy; return { mode, pending, processing, reason, viewStatus }; }
      transition(action, args = {}) {
        const result = invoke('sessionTransition', { session: this.policy, args: { action, now: this.now(), ...args } });
        this.policy = result.session;
        if (result.abort) { this.queue = []; this.inFlight?.controller.abort(); }
        for (const event of result.events) {
          if (this.onEvent(event.kind, { documentId: event.documentId, reason: event.reason }) === false)
            this.policy = invoke('sessionTransition', { session: this.policy, args: { action: 'event_failure', now: this.now() } }).session;
        }
        this.onState(this.state);
        return result;
      }
      start(metadata) { this.transition('start', { documentId: metadata?.documentId || '', confirmed: metadata?.samePatient === true }); this.metadata = { ...metadata }; }
      pause(reason, gap = false) { this.transition('pause', { reason, gap }); }
      resume() { this.transition('resume'); }
      stop(reason) { this.transition('stop', { reason }); }
      observe(signature, makeSnapshot) {
        if (!this.transition('observe', { signature }).accept) return false;
        return this.submit(makeSnapshot(), signature);
      }
      submit(snapshot, signature = null) {
        if (!this.transition('submit', { signature }).accept) return false;
        this.queue.push({ ...snapshot, ...this.metadata, generation: this.generation, viewSignature: signature });
        void this.drain(); return true;
      }
      async drain() {
        if (!this.transition('begin').accept) return;
        const job = this.queue.shift(); job.controller = new AbortController(); this.inFlight = job;
        let retained = false;
        try {
          retained = await this.process(job, { signal: job.controller.signal, isCurrent: () => job.generation === this.generation }) === true;
        } catch (error) {
          this.transition('failure', { generation: job.generation, reason: String(error.message || error).slice(0, 350) });
        } finally {
          this.inFlight = null;
          this.transition('finish', { generation: job.generation, signature: job.viewSignature, retained });
          if (this.queue.length) void this.drain();
        }
      }
    }
    root.LightenSession = { ReadingSession };
    reset();
  } catch (error) {
    root.LightenCore = null;
    root.LightenSession = null;
    root.LightenBootError = 'The local WebAssembly engine could not start. Use a browser with JavaScript and WebAssembly enabled. No case has been opened.';
  }
})(globalThis);
