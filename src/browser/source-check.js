/* Development-only file-store checks. Native File/Blob/image decoding, simulated disk permissions. */
(function (root) {
  'use strict';
  class TestFileHandle {
    constructor() { this.bytes = new Uint8Array(); this.modified = 1; this.failWrite = false; this.failClose = false; this.failRead = false; }
    async getFile() {
      if (this.failRead) throw Error('Fictional file read denied');
      return new File([this.bytes], 'SYN.lighten.evidence', { lastModified: this.modified });
    }
    async createWritable({ keepExistingData }) {
      let parts = keepExistingData ? [this.bytes] : [], position = keepExistingData ? this.bytes.length : 0, aborted = false;
      return {
        seek: async offset => { if (offset !== position) throw Error('Test handle only supports append'); },
        write: async bytes => {
          if (this.failWrite) throw Error('Fictional disk full');
          parts.push(bytes.slice()); position += bytes.length;
        },
        close: async () => {
          if (aborted || this.failClose) throw Error('Fictional file commit failed');
          const next = new Uint8Array(position); let offset = 0;
          for (const part of parts) { next.set(part, offset); offset += part.length; }
          this.bytes = next; this.modified++;
        },
        abort: async () => { aborted = true; parts = []; },
      };
    }
  }
  async function changeCheckpoint(file, edit) {
    const encoder = new TextEncoder();
    const tail = await file.slice(Math.max(0, file.size - 512)).text();
    const footer = JSON.parse(tail.trimEnd().split('\n').at(-1));
    const manifest = JSON.parse(await file.slice(footer.offset, footer.offset + footer.bytes).text());
    edit(manifest);
    const content = encoder.encode(JSON.stringify(manifest));
    const sha256 = [...new Uint8Array(await crypto.subtle.digest('SHA-256', content))].map(n => n.toString(16).padStart(2, '0')).join('');
    return new File([file.slice(0, footer.offset), content, '\n',
      JSON.stringify({ ...footer, bytes: content.length, sha256 }), '\n'], 'changed.lighten.evidence');
  }
  async function checkCloseDuringOpen(assert) {
    const handle = new TestFileHandle();
    let started, deliver, aborted = false, wrote = false;
    const opening = new Promise(resolve => { started = resolve; });
    handle.createWritable = () => new Promise(resolve => {
      deliver = resolve;
      started();
    });
    const file = new LightenSources.SourceFile({
      handle, caseId: 'SYN-CLOSE', limits: { fileBytes: 1024 },
    });
    const pending = file.initialize();
    await opening;
    await file.abort();
    deliver({
      async abort() { aborted = true; },
      async write() { wrote = true; },
    });
    let rejected = false;
    try { await pending; } catch { rejected = true; }
    assert(rejected && aborted && !wrote && !file.writer && file.position === 0,
      'A late file writer outlived its case or wrote after closure');
  }

  async function checkCloseBeforeCommit(C, dictionary, source, assert) {
    C.reset();
    const record = C.addCapture(C.newCase(dictionary, 'SYN-CANCEL', ''), {
      ...source, documentId: 'Fictional letter', documentDate: '', relation: 'unknown',
      samePatient: true, text: 'Weight: 64.2 kg.', confidence: 95,
    }).record;
    const handle = new TestFileHandle();
    const getFile = handle.getFile.bind(handle), create = handle.createWritable.bind(handle);
    let entered, release, writing = false, committed = false, aborted = false;
    const paused = new Promise(resolve => { entered = resolve; });
    const gate = new Promise(resolve => { release = resolve; });
    handle.createWritable = async options => {
      const writer = await create(options);
      writing = true;
      return { ...writer,
        close: async () => { committed = true; await writer.close(); },
        abort: async () => { aborted = true; await writer.abort(); },
      };
    };
    // After staging the checkpoint, flush checks the original file before close.
    handle.getFile = async () => {
      if (writing) { entered(); await gate; }
      return getFile();
    };
    const pending = C.enableSourceFile(record, handle).then(() => false, () => true);
    await Promise.race([paused, pending.then(() => { throw Error('Checkpoint never reached the commit check'); })]);
    await C.closeSourceFile();
    assert(aborted, 'Case closure missed the writer preparing its first checkpoint');
    C.reset();
    C.newCase(dictionary, 'SYN-AFTER-CANCEL', '');
    release();
    assert(await pending && !committed && !handle.bytes.length && !C.sourceStats().fileBacked &&
      !C.sourceStats().uniqueImages, 'Cancelled case wrote its checkpoint or entered another case');
  }

  async function run({ C, dictionary, assert, makeImage, progress = () => {} }) {
    await checkCloseDuringOpen(assert);
    C.reset();
    let record = C.newCase(dictionary, 'SYN-LONG-SESSION', '2025-04-29');
    const handle = new TestFileHandle();
    record = await C.enableSourceFile(record, handle);
    let peakBuffer = 0;
    const images = [];
    for (let i = 0; i < 40; i++) images.push(await makeImage(i));
    for (let i = 0; i < 600; i++) {
      const source = images[i % 40];
      const image = await C.prepareSource(record, source.image);
      record = C.addCapture(record, { ...source, image, documentId: 'Fictional document ' + Math.floor(i / 40),
        documentDate: '2025-04-29', relation: 'procedure', text: 'Weight: 64.2 kg.',
        words: [{ text: 'Weight:', start: 0, end: 7, bbox: { x0: 15, y0: 16, x1: 104, y1: 41 } },
          { text: '64.2', start: 8, end: 12, bbox: { x0: 108, y0: 16, x1: 165, y1: 41 } },
          { text: 'kg.', start: 13, end: 16, bbox: { x0: 168, y0: 16, x1: 205, y1: 41 } }],
        confidence: 95, samePatient: true }).record;
      const stats = C.sourceStats(); peakBuffer = Math.max(peakBuffer, stats.bufferedBytes);
      assert(record.captures.every(c => c.image.startsWith('lighten-image:')), 'Active case retained encoded images');
      assert(stats.bufferedBytes <= 8000000, 'Source buffer exceeded its byte budget');
      if (i % 100 === 99) progress(`Local evidence file: ${i + 1}/600 views`);
    }
    assert(record.captures.length === 600 && C.sourceStats().uniqueImages === 40, 'Views duplicated stored image payloads');
    const candidate = record.candidates.find(c => c.field === '2.03');
    record = C.reviewField(record, '2.03', { status: 'accepted', value: '64.2 kg', code: '', evidence: [candidate.id], reviewer: 'SR', note: 'Checked fictional source' });
    record = C.saveDraft(record, '2.03', { status: 'accepted', value: '65.2 kg', code: '', evidence: [candidate.id], reviewer: 'SR', note: 'Unfinished edit' });
    await C.saveSourceFile(record);
    assert(C.sourceStats().bufferedBytes === 0, 'Committed image payloads remained in the source buffer');
    const saved = await handle.getFile(), firstSource = await C.sourceURL(record.captures[0].image);
    C.reset(); assert(C.sourceStats().uniqueImages === 0, 'New case retained preceding image data');
    record = await C.openSourceFile(saved);
    assert(record.captures.length === 600 && record.drafts[0].value === '65.2 kg', 'Evidence reopen lost case data/drafts');
    assert(record.captures.every(c => c.words.length === 3 && c.words[1].text === '64.2'), 'Immutable cached OCR words were corrupted between requests');
    assert(await C.sourceURL(record.captures[0].image) === firstSource, 'Source bytes changed on reopening');
    assert(!C.exportCSV(record).includes('"accepted","64.2 kg"'), 'Saved draft appeared as confirmed');
    let denied = false;
    try { await C.prepareSource(record, images[0].image); } catch { denied = true; }
    assert(denied && C.sourceStats().readOnly, 'Reopened archive accepted writes without explicit file selection');
    const recovered = new TestFileHandle(); record = await C.enableSourceFile(record, recovered);
    const changed = await makeImage(99);
    const beforeInvalid = recovered.bytes.length, imagesBeforeInvalid = C.sourceStats().uniqueImages;
    let invalidRejected = false;
    try { await C.prepareSource(record, changed.image, { ...changed, documentId: 'Fictional invalid source', documentDate: '', relation: 'invalid',
      text: 'Weight: 64.2 kg.', words: [], confidence: 95, samePatient: true }); } catch { invalidRejected = true; }
    assert(invalidRejected && recovered.bytes.length === beforeInvalid && C.sourceStats().uniqueImages === imagesBeforeInvalid,
      'An invalid capture appended or retained a new image before validation');
    recovered.failWrite = true;
    let failed = false;
    try { await C.prepareSource(record, changed.image); } catch { failed = true; }
    assert(failed && record.captures.length === 600, 'Failed image write changed the retained case');
    assert(await C.sourceURL(record.captures[0].image) === firstSource, 'Disk failure destroyed preceding sources');
    const replacement = new TestFileHandle(); record = await C.enableSourceFile(record, replacement);
    await C.saveSourceFile(record);
    const intact = await replacement.getFile();
    // Source/metadata corruption, truncation and invalid image dimensions must reject atomically.
    const bytes = new Uint8Array(await intact.arrayBuffer());
    const corrupted = bytes.slice(), prefix = new TextEncoder().encode('data:image/png;base64,');
    let sourceOffset = -1;
    for (let i = 0; i <= bytes.length - prefix.length; i++) {
      if (prefix.every((value, j) => bytes[i + j] === value)) { sourceOffset = i; break; }
    }
    assert(sourceOffset >= 0, 'Synthetic file has no image payload');
    corrupted[sourceOffset + prefix.length + 64] ^= 1;
    const wrongDimensions = await changeCheckpoint(intact, manifest => { manifest.record.captures[0].width++; });
    const wrongPatient = await changeCheckpoint(intact, manifest => { manifest.record.id = 'a-different-patient'; });
    for (const damaged of [new File([corrupted], 'corrupt.lighten.evidence'), intact.slice(0, intact.size - 1), wrongDimensions, wrongPatient]) {
      C.reset(); let rejected = false;
      try { await C.openSourceFile(damaged); } catch { rejected = true; }
      assert(rejected && C.sourceStats().uniqueImages === 0, 'Damaged archive opened or leaked registered source images');
    }
    C.reset(); record = await C.openSourceFile(intact);
    const closing = new TestFileHandle(); record = await C.enableSourceFile(record, closing);
    const pending = await C.prepareSource(record, changed.image);
    record = C.addCapture(record, { ...changed, image: pending, documentId: 'Fictional pending source', documentDate: '', relation: 'unknown',
      text: 'Weight: 64.2 kg.', words: [], confidence: 95, samePatient: true }).record;
    closing.failClose = true; let commitFailed = false;
    try { await C.saveSourceFile(record); } catch { commitFailed = true; }
    assert(commitFailed, 'Failed file commit was reported as saved');
    assert(await C.sourceURL(record.captures[0].image) === firstSource, 'Failed commit destroyed committed images');
    assert(await C.sourceURL(pending) === changed.image, 'Failed commit lost a pending image accepted into the case');
    closing.failClose = false;
    record = await C.enableSourceFile(record, closing);
    await C.saveSourceFile(record);
    assert(record.captures.length === 601, 'Recovering to the same file lost pending evidence');
    const externalChange = await makeImage(100);
    const externalId = await C.prepareSource(record, externalChange.image);
    record = C.addCapture(record, { ...externalChange, image: externalId, documentId: 'Fictional last source', documentDate: '', relation: 'unknown',
      text: 'Weight: 64.2 kg.', words: [], confidence: 95, samePatient: true }).record;
    closing.modified++;
    const beforeExternalSave = closing.bytes.slice(); let externalRejected = false;
    try { await C.saveSourceFile(record); } catch { externalRejected = true; }
    assert(externalRejected && closing.bytes.every((value, i) => value === beforeExternalSave[i]), 'An external file change was silently overwritten');
    assert(await C.sourceURL(externalId) === externalChange.image, 'External-file rejection lost pending source evidence');
    const protectedBytes = closing.bytes.slice();
    C.reset();
    const nextPatient = C.newCase(dictionary, 'SYN-DIFFERENT-PATIENT', '2025-04-29');
    let wrongCase = false;
    try { await C.enableSourceFile(nextPatient, closing); } catch { wrongCase = true; }
    assert(wrongCase && closing.bytes.every((value, i) => value === protectedBytes[i]), 'A different patient overwrote the preceding evidence file');
    C.reset();
    let cancelled = false;
    try {
      await C.openSourceFile(intact, { onProgress: () => { C.reset(); C.newCase(dictionary, 'SYN-NEW-DURING-OPEN', ''); } });
    } catch { cancelled = true; }
    assert(cancelled && !C.sourceStats().fileBacked && C.sourceStats().uniqueImages === 0, 'An obsolete archive opening entered the new patient case');
    C.reset();
    let raced = C.newCase(dictionary, 'SYN-OLD-WRITE', '');
    const slowHandle = new TestFileHandle(); raced = await C.enableSourceFile(raced, slowHandle);
    const create = slowHandle.createWritable.bind(slowHandle);
    let entered, release;
    const started = new Promise(resolve => { entered = resolve; });
    const gate = new Promise(resolve => { release = resolve; });
    slowHandle.createWritable = async options => {
      const writer = await create(options);
      return { ...writer, write: async bytes => { entered(); await gate; await writer.write(bytes); } };
    };
    const oldWrite = C.prepareSource(raced, images[0].image).then(() => false, () => true);
    await Promise.race([started, oldWrite.then(() => { throw Error('Delayed test write never started'); })]);
    C.reset(); C.newCase(dictionary, 'SYN-NEW-DURING-WRITE', '');
    release();
    assert(await oldWrite && !C.sourceStats().fileBacked && C.sourceStats().uniqueImages === 0, 'An obsolete pending image entered the new patient case');
    await checkCloseBeforeCommit(C, dictionary, images[0], assert);
    C.reset();
    return { capturedViews: 600, documents: 15, uniqueImages: 40, peakSourceBufferBytes: peakBuffer, fileBytes: saved.size };
  }
  root.LightenFileTests = { TestFileHandle, run };
})(globalThis);
