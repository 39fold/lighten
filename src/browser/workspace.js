/* Browser resources for the general reader. Document and model rules live in Odin. */
"use strict";
globalThis.LightenWorkspace = { mount({ pool, download, releaseStream, auditActive }) {
  const C = LightenCore, mode = document.getElementById('app-mode');
  const $ = id => document.getElementById('ws-' + id);
  const panel = document.getElementById('workspace-app'), audit = document.getElementById('audit-app');
  // Only the deployment tool can set this value. A saved workspace never chooses a server.
  const intranet = document.documentElement.dataset.intranet;
  const wrongSite = !!intranet && (location.protocol !== 'https:' || location.origin !== intranet);
  $('file-help').hidden = location.protocol !== 'file:';
  if (intranet) {
    $('service-title').textContent = 'Your organisation’s AI';
    $('transfer').textContent = wrongSite
      ? 'Open your organisation’s Lighten bookmark to connect. This copy can still read and search offline.'
      : 'Connect to ' + intranet + ' to see available models. No document text is sent yet.';
    $('connect').textContent = 'Connect to AI';
    $('connect').hidden = $('setup').hidden = $('model-options').hidden = wrongSite;
    $('connection-number').hidden = wrongSite;
    $('service-help').textContent = 'Use your usual work sign-in. If you cannot connect, check your organisation’s network or contact IT.';
    $('connected-label').textContent = 'Connected to ' + intranet + ' · Cloud disabled';
    $('destination').textContent = 'Your task, any question, selected text, source details and gap count go to ' + intranet + '. Images stay here.';
    $('run').setAttribute('aria-describedby', 'ws-run-scope ws-destination');
  }
  const video = $('video'), preview = $('preview'), selected = new Set();
  let workspace = C.workspaceNew(), active = null, matches = [], warnings = [], dirty = false;
  let source = null, region = null, stream = null, timer, generation = 0;
  let loading = false, picking = false, manual = null, ai = null, handoff = null, models = [];
  let demoIds = [];
  let authorised = false;
  let step = 'collect', pinned = false, modelInfo = null, plan = null, fitTimer, modelBlocked = true;
  const panes = { collect: $('collect'), explore: $('sources'), ask: $('ai') };
  const call = (op, args) => C.workspaceCall('workspace' + op, workspace, args);
  const say = message => { $('notice').textContent = message; };
  const fail = (error, retry = '') => {
    if (retry === 'run' && !models.length) retry = 'connect';
    if (retry === 'import') retry = 'reply';
    const slot = retry === 'reply' ? $('import-error') : $(retry + '-error');
    const target = retry && $(retry);
    const local = slot && target && !target.disabled && target.getClientRects().length;
    (local ? slot : $('global-error')).append($('error'));
    $('error').textContent = error.message || String(error);
    $('error').hidden = false;
    if (local) target.setAttribute('aria-describedby', ('ws-error ' + (target.getAttribute('aria-describedby') || '')).trim());
    (local ? target : $('error')).focus();
  };
  function clearError() {
    $('error').hidden = true;
    const retry = panel.querySelector('[aria-describedby~="ws-error"]');
    if (retry) {
      const scope = retry.getAttribute('aria-describedby').replace('ws-error', '').trim();
      if (scope) retry.setAttribute('aria-describedby', scope);
      else retry.removeAttribute('aria-describedby');
    }
  }
  const guard = (fn, retry) => async event => {
    if (panel.hidden) return;
    clearError();
    try { await fn(event); } catch (error) { if (!panel.hidden) fail(error, retry); }
  };
  const node = (tag, text) => {
    const item = document.createElement(tag);
    item.textContent = text;
    return item;
  };
  const session = new LightenSession.ReadingSession({
    process: (input, context) => recognise(input, context, true),
    onState: controls,
    onEvent(kind, metadata) {
      if (kind !== 'gap') return;
      try { gap(metadata); } catch (error) { fail(error); return false; }
    },
  });

  function go(next, focus) {
    clearError();
    step = next;
    for (const [name, pane] of Object.entries(panes)) {
      pane.hidden = name !== step;
      const button = $(name + '-step');
      if (name === step) button.setAttribute('aria-current', 'step');
      else button.removeAttribute('aria-current');
    }
    if (step === 'explore' && active) pinned = true;
    if (step === 'ask') checkFit();
    controls();
    if (focus) {
      // Keep navigation and sharing controls in sight when there is room.
      panel.scrollIntoView({ block: 'start' });
      $(focus).focus({ preventScroll: true });
      $(focus).scrollIntoView({ block: 'nearest' });
    }
  }
  $('collect-step').onclick = () => go('collect', source ? 'preview-heading' : 'heading');
  $('explore-step').onclick = () => go('explore', 'sources-heading');
  $('ask-step').onclick = () => go('ask', 'ai-heading');
  $('edit-selection').onclick = $('explore-step').onclick;

  function controls() {
    const { mode: state, pending, processing, reason, viewStatus } = session.state;
    const reading = state === 'reading', paused = state === 'paused';
    const availability = C.workspaceControls({
      session: session.state, manual: !!manual, loading, preview: !!source, region: !!region,
      confirmed: $('confirm').checked, requesting: !!ai, handoff: !!handoff, selected: !!selected.size,
      connected: !!models.length, authorised,
      hasViews: !!workspace.captures.length, modelBlocked,
      missingInput: $('task').value === 'question' && !$('question').value.trim(),
    });
    for (const control of availability) $(control.id).disabled = control.disabled;
    mode.disabled = !!manual || processing || pending > 0 || loading;
    $('stop-picker').hidden = !picking;
    $('start').hidden = !!source;
    $('live').hidden = !stream;
    $('pause').hidden = !reading;
    $('resume').hidden = !paused;
    $('auto').hidden = reading || paused;
    $('discard').hidden = !!stream;
    $('sharing').hidden = !stream;
    $('collection').hidden = !source;
    $('cancel-read').hidden = !manual;
    const status = [reading ? 'Reading shared window' : paused ? 'Reading paused' : 'Sharing · Preview only',
      processing ? 'OCR in progress' : '', pending ? pending + ' waiting' : '', viewStatus, reason].filter(Boolean).join(' · ');
    if ($('session-status').textContent !== status) $('session-status').textContent = status;
    $('service').hidden = !selected.size && !models.length && !ai;
    $('review-selection').hidden = !selected.size;
    $('manual').hidden = !selected.size;
    $('ask-note').hidden = !reading && !processing && !pending;
    $('ask-note').textContent = reading ? 'Pause reading above to run a task.' : 'Wait for pending views to finish reading.';
    $('connect-intro').hidden = !!models.length;
    $('connected').hidden = !models.length;
    $('advanced').hidden = !modelInfo;
    $('direct').hidden = !!handoff;
    $('task-number').hidden = wrongSite || !!handoff;
    $('send').hidden = !modelInfo || !selected.size || !!handoff;
    $('ai-scope').hidden = !$('send').hidden;
    $('manual-label').textContent = handoff ? 'Finish or cancel your manual prompt' : 'Manual handoff';
    $('cancel-ai').hidden = !ai;
    $('handoff').hidden = !handoff;
    for (const box of $('source-list').querySelectorAll('input')) box.disabled = $('select-all').disabled;
  }

  function highlight(target, text, quote, start = 0) {
    const i = quote ? text.indexOf(quote, start) : -1;
    if (i < 0) target.textContent = text;
    else target.replaceChildren(text.slice(0, i), node('mark', quote), text.slice(i + quote.length));
  }
  function showSource(capture, quote = '') {
    active = capture;
    $('latest').hidden = !active || active === workspace.captures.at(-1);
    for (const row of $('source-list').children) {
      const button = row.querySelector('button');
      if (row.dataset.source === active?.id) button.setAttribute('aria-current', 'true');
      else button.removeAttribute('aria-current');
    }
    $('source-view').hidden = !active;
    $('text').replaceChildren();
    $('image').removeAttribute('src');
    $('source-heading').textContent = $('source-quality').textContent = '';
    if (!active) return;
    $('source-heading').textContent = label(active);
    $('source-quality').textContent = active.width + ' × ' + active.height + ' · ' +
      (active.confidence == null ? 'Confidence unavailable' : 'OCR confidence ' + Math.round(active.confidence) + '%');
    $('source-quality').textContent += ' ' + warnings[workspace.captures.indexOf(active)];
    $('image').src = active.image;
    highlight($('text'), active.text, quote);
    $('text').scrollTop = 0;
  }
  function label(c) {
    return 'View ' + (workspace.captures.indexOf(c) + 1) + ' · ' + c.documentId + (c.documentDate ? ' · ' + c.documentDate : '');
  }
  function inspect(c, quote) {
    pinned = true;
    showSource(c, quote);
    $('text').focus();
    $('text').querySelector('mark')?.scrollIntoView({ block: 'center' });
  }
  function focusHeading(heading) {
    heading.focus({ preventScroll: true });
    heading.scrollIntoView({ block: 'start' });
  }
  $('latest').onclick = () => inspect(workspace.captures.at(-1));
  function zoom(c) {
    $('zoom-heading').textContent = label(c);
    $('pan').querySelector('img').src = c.image;
    $('zoom').showModal();
    $('pan').scrollTo(0, 0);
  }
  $('image-link').onclick = () => { pinned = true; zoom(active); };
  $('zoom').onclose = () => $('zoom').querySelector('img').removeAttribute('src');

  function checkCitation(claim, citation, c) {
    $('citation-heading').textContent = label(c);
    $('claim').textContent = claim.text;
    $('quote').textContent = citation.quote;
    $('cited-image').src = c.image;
    $('cited-link').onclick = () => zoom(c);
    const positions = [];
    for (let i = c.text.indexOf(citation.quote); i >= 0; i = c.text.indexOf(citation.quote, i + 1)) positions.push(i);
    let index = 0;
    function reveal() {
      $('occurrences').textContent = positions.length > 1
        ? 'This quotation occurs more than once. Check each context. Showing ' + (index + 1) + ' of ' + positions.length + '.'
        : 'Compare the highlighted text with the original. A matching quote can still be misinterpreted.';
      highlight($('cited-text'), c.text, citation.quote, positions[index]);
      const mark = $('cited-text').querySelector('mark');
      if (mark) $('cited-text').scrollTop = mark.offsetTop - $('cited-text').clientHeight / 3;
    }
    $('next-match').hidden = positions.length < 2;
    $('next-match').onclick = () => { index = (index + 1) % positions.length; reveal(); };
    $('citation').showModal();
    reveal();
  }
  $('citation').onclose = () => {
    $('cited-image').removeAttribute('src');
    $('next-match').onclick = $('cited-link').onclick = null;
    for (const id of ['claim', 'quote', 'cited-text', 'citation-heading']) $(id).textContent = '';
  };

  function selection() {
    const list = workspace.captures.filter(c => selected.has(c.id));
    const hidden = list.filter(c => !matches.includes(c.id)).length;
    const scope = list.length + ' of ' + workspace.captures.length + ' views selected for AI' +
      (hidden ? ', including ' + hidden + ' hidden by search.' : '');
    for (const id of ['selection', 'ai-scope', 'run-scope', 'manual-scope']) {
      const summary = $(id);
      summary.classList.toggle('hidden-selection', hidden > 0);
      summary.textContent = id === 'ai-scope' && !list.length ? 'Choose the views you want to ask about.' : scope;
    }
    updateRunLabel();
    $('ask-selected').textContent = list.length ? 'Ask about ' + list.length + ' selected ' + (list.length === 1 ? 'view' : 'views') : 'Tick views to ask about them';
    $('select-all').textContent = 'Select all ' + workspace.captures.length;
    $('select-none').hidden = $('ask-clear').hidden = !list.length;
    $('select-matches').hidden = !$('query').value.trim() || !matches.length;
    $('select-matches').textContent = 'Select ' + matches.length + (matches.length === 1 ? ' match' : ' matches');
    $('ask-all').hidden = list.length === workspace.captures.length;
    $('ask-all').textContent = 'Use all ' + workspace.captures.length + (workspace.captures.length === 1 ? ' view' : ' views');
    $('included').replaceChildren(...list.map(c => node('li', label(c) + (matches.includes(c.id) ? '' : ' · Hidden by search'))));
    $('preview-text').hidden = !list.length;
    $('payload').textContent = list.map(c => label(c) + '\n' + c.text).join('\n\n');
    if (step === 'ask') checkFit();
    controls();
  }
  function search() {
    const focused = document.activeElement;
    const previous = $('source-list').contains(focused) ? focused.closest('li')?.dataset.source : null;
    const query = $('query').value.trim();
    const hits = query ? call('Search', { query }) : workspace.captures.map(c => ({ sourceId: c.id }));
    matches = hits.map(h => h.sourceId);
    $('search-status').textContent = matches.length + ' matching views' + (query ? ' · Search checks OCR text and document names.' : '');
    $('source-list').replaceChildren(...hits.map(hit => {
      const c = workspace.captures.find(c => c.id === hit.sourceId);
      const item = document.createElement('li'), check = document.createElement('input'), caption = document.createElement('label');
      item.dataset.source = c.id;
      check.type = 'checkbox';
      check.checked = selected.has(c.id);
      check.setAttribute('aria-label', 'Include ' + label(c) + ' for AI');
      check.onchange = () => { if (check.checked) selected.add(c.id); else selected.delete(c.id); selection(); };
      caption.append(check);
      const button = node('button', label(c) + (warnings[workspace.captures.indexOf(c)] ? ' · Check OCR' : ''));
      if (c === active) button.setAttribute('aria-current', 'true');
      if (hit.excerpt) {
        const snippet = document.createElement('span');
        highlight(snippet, hit.excerpt, hit.match);
        button.append(snippet);
      }
      button.onclick = () => inspect(c, hit.match);
      item.append(caption, button);
      return item;
    }));
    selection();
    if (previous) {
      const row = [...$('source-list').children].find(item => item.dataset.source === previous);
      row?.querySelector(focused.tagName === 'INPUT' ? 'input' : 'button').focus({ preventScroll: true });
    }
  }
  function select(ids) {
    selected.clear();
    for (const id of ids) selected.add(id);
    search();
  }
  $('query').oninput = guard(search);
  $('select-all').onclick = () => select(workspace.captures.map(c => c.id));
  $('select-none').onclick = () => {
    select([]);
    ($('select-matches').hidden ? $('select-all') : $('select-matches')).focus();
  };
  $('ask-all').onclick = () => {
    $('select-all').onclick();
    (wrongSite ? $('task') : models.length ? $('model') : $('connect')).focus();
  };
  $('ask-clear').onclick = () => {
    select([]);
    $('ask-all').focus();
  };
  $('ask-selected').onclick = $('ask-step').onclick;
  $('select-matches').onclick = () => select(matches);
  $('use-view').onclick = () => {
    select([active.id]);
    go('ask', 'ai-heading');
  };

  function changed() {
    dirty = true;
    $('saved-row').hidden = true;
    $('saved').checked = false;
    if (handoff) clearPrompt();
  }
  function render() {
    const view = call('View');
    warnings = view.warnings;
    $('management').hidden = !workspace.captures.length && !workspace.gaps.length;
    $('demo-card').hidden = !$('management').hidden;
    $('challenge').hidden = !demoIds.length || demoIds.length !== workspace.captures.length;
    $('latest').hidden = !active || active === workspace.captures.at(-1);
    $('capacity').textContent = $('management').hidden ? '' : workspace.captures.length + '/' + view.maxCaptures +
      ' views · ' + (view.bytes / 1e6).toFixed(1) + '/' + view.maxBytes / 1e6 + ' MB · ' + (dirty ? 'Save before closing' : 'Saved copy available');
    $('gaps').hidden = !workspace.gaps.length;
    $('gap-list').replaceChildren(...workspace.gaps.map(g => node('li', g.at + ' · ' + g.documentId + ' · ' + g.reason)));
    $('answers-panel').hidden = !workspace.answers.length;
    // Existing drafts are immutable. Preserve focus and open citations while
    // new views are collected, updating only coverage and freshness.
    const existing = new Map([...$('answers').children].map(a => [a.dataset.id, a]));
    workspace.answers.forEach((answer, i) => {
      const status = (view.stale[i] ? 'Earlier draft — the source collection has changed. Run again. ' : '') +
        'Based on ' + answer.sourceIds.length + ' of ' + workspace.captures.length + ' current views. ' +
        (workspace.gaps.length ? 'Current collection gaps: ' + workspace.gaps.length + '. Revisit missed views. ' : '') +
        'Other material may be unread.';
      const previous = existing.get(answer.id);
      if (previous) { previous.querySelector('.coverage').textContent = status; return; }
      const article = document.createElement('article');
      article.className = 'workspace-answer';
      article.dataset.id = answer.id;
      article.append(node('h4', answer.question || (answer.task === 'summary' ? 'Summary' : 'Key points')),
        node('p', answer.model + (answer.gateway ? ' via ' + answer.gateway : '') + ' · ' + answer.created + ' · Unverified draft'));
      const coverage = node('p', status);
      coverage.className = 'coverage';
      article.append(coverage);
      const find = id => workspace.captures.find(c => c.id === id);
      article.append(node('p', 'Sources used: ' + answer.sourceIds.map(id => label(find(id))).join(' • ')));
      for (const claim of answer.claims) {
        article.append(node('p', claim.text));
        for (const citation of claim.citations) {
          const c = find(citation.sourceId), button = node('button', 'Check ' + label(c));
          button.onclick = () => checkCitation(claim, citation, c);
          article.append(node('blockquote', citation.quote), button);
        }
      }
      if (answer.limitations) article.append(node('p', 'Model limitations: ' + answer.limitations));
      $('answers').prepend(article);
    });
    search();
  }
  function gap(metadata) {
    workspace = call('Gap', metadata);
    changed();
    render();
  }
  $('title').onchange = guard(() => {
    try { workspace = call('Title', { title: $('title').value.trim() }); changed(); render(); }
    finally { $('title').value = workspace.title; }
  });
  $('save').onclick = guard(() => {
    download('lighten.workspace.json', JSON.stringify(workspace), 'application/json');
    $('saved-row').hidden = false;
    say('Check that the workspace file finished downloading. Pending previews are excluded.');
  });
  $('saved').onchange = () => {
    dirty = !$('saved').checked;
    render();
  };
  $('export').onclick = guard(() => download('lighten.ocr.txt', call('Text'), 'text/plain;charset=utf-8'));


  // Keep the captured frame stable across hashing, queueing and worker calls.
  function checkFrame() {
    if (stream && (video.videoWidth !== region.frameWidth || video.videoHeight !== region.frameHeight))
      throw Error('Window size changed. Pause and choose Change document to confirm a new area.');
  }
  function draw() {
    checkFrame();
    const { x, y, w, h } = region;
    const ctx = preview.getContext('2d', { willReadFrequently: true });
    ctx.fillStyle = '#fff';
    ctx.fillRect(0, 0, preview.width, preview.height);
    ctx.drawImage(source, x, y, w, h, 0, 0, preview.width, preview.height);
    return ctx;
  }
  function snapshot(canvas = preview, capturedAt = new Date().toISOString()) {
    return { image: canvas.toDataURL('image/png'), width: canvas.width, height: canvas.height, capturedAt };
  }
  async function tick(owner) {
    if (owner !== generation || !stream) return;
    try {
      if (region && !document.hidden) {
        const ctx = draw();
        if (session.state.mode === 'reading') {
          const epoch = session.generation, frame = region;
          const pixels = ctx.getImageData(0, 0, preview.width, preview.height);
          const capturedAt = new Date().toISOString();
          const hash = await crypto.subtle.digest('SHA-256', pixels.data);
          if (owner !== generation || frame !== region || epoch !== session.generation ||
              document.hidden || session.state.mode !== 'reading') return;
          session.observe(pixels.width + 'x' + pixels.height + ':' + [...new Uint8Array(hash)].join(','), () => {
            const canvas = document.createElement('canvas');
            canvas.width = pixels.width;
            canvas.height = pixels.height;
            canvas.getContext('2d').putImageData(pixels, 0, 0);
            return snapshot(canvas, capturedAt);
          });
        }
      }
    } catch (error) {
      if (owner !== generation) return;
      region = null;
      $('confirm').checked = false;
      session.pause(error.message, true);
      fail(error);
    } finally {
      if (owner === generation && stream) timer = setTimeout(() => tick(owner), 400);
    }
  }
  const dims = () => stream ? [video.videoWidth, video.videoHeight] : [source.width, source.height];
  function crop() {
    const [width, height] = dims();
    const [x, y, w, h] = ['x', 'y', 'width', 'height'].map(id => $(id).valueAsNumber);
    const area = C.validateCrop({ x, y, w, h }, width, height);
    const size = C.captureDimensions(w, h);
    region = { ...area, frameWidth: width, frameHeight: height };
    preview.width = size.width;
    preview.height = size.height;
    draw();
    $('confirm').checked = false;
    $('quality').textContent = (size.resized ? 'Reduced to ' : 'OCR view · ') + size.width + ' × ' + size.height +
      ' pixels. Check readability and crop if needed. Only this area will be retained.';
    controls();
  }
  function prepare() {
    const [width, height] = dims();
    $('x').value = $('y').value = 0;
    $('width').value = width;
    $('height').value = height;
    $('document').value = call('NextDocument');
    $('date').value = '';
    $('crop-options').open = false;
    crop();
    say('Check the preview, then choose Read this view.');
  }
  function stop() {
    generation++;
    clearTimeout(timer);
    manual?.abort();
    session.stop('Sharing stopped.');
    releaseStream(stream);
    video.srcObject = null;
    source = region = stream = null;
    preview.width = preview.height = 0;
    $('document').value = $('date').value = '';
    $('confirm').checked = false;
    loading = picking = false;
    controls();
  }
  async function load(open) {
    if (handoff) throw Error('Finish or cancel the manual prompt in Ask before collecting more views.');
    if (loading || source || manual || ai) throw Error('Finish or discard the current preview first.');
    go('collect');
    const owner = ++generation;
    loading = true;
    controls();
    try {
      const image = await open();
      if (owner !== generation) return;
      source = image;
      prepare();
      focusHeading($('preview-heading'));
    } catch (error) {
      if (owner === generation) { stop(); throw error; }
    } finally {
      if (owner === generation) { loading = false; controls(); }
    }
  }
  async function readImage(url, expected) {
    const image = new Image();
    image.decoding = 'async';
    await new Promise((resolve, reject) => {
      image.onload = resolve;
      image.onerror = () => reject(Error('The browser could not load this image.'));
      image.src = url;
    });
    // Check native dimensions before asking the browser for decoded pixels.
    C.captureDimensions(image.naturalWidth, image.naturalHeight);
    if (expected && (image.naturalWidth !== expected.width || image.naturalHeight !== expected.height))
      throw Error('Saved image size mismatch.');
    await image.decode();
    return image;
  }
  function imageFile(file) {
    return load(async () => {
      if (file.size > 16000000 || !['image/png', 'image/jpeg', 'image/webp'].includes(file.type))
        throw Error('Choose a PNG, JPEG or WebP up to 16 MB.');
      const url = URL.createObjectURL(file);
      try { return await readImage(url); }
      finally { URL.revokeObjectURL(url); }
    });
  }
  $('file').onchange = guard(async event => {
    const file = event.target.files[0];
    $('file').value = '';
    if (file) await imageFile(file);
  });
  document.addEventListener('paste', event => {
    if (panel.hidden) return;
    const file = [...event.clipboardData.files].find(f => f.type.startsWith('image/'));
    if (file) { event.preventDefault(); void guard(() => imageFile(file))(); }
  });
  // Draw the fictional documents at reading size. Only the resulting pixels
  // go to the worker. Search, saved text and model inputs use real OCR.
  function demoPage(page) {
    const canvas = document.createElement('canvas');
    canvas.width = 1280; canvas.height = 460;
    const ctx = canvas.getContext('2d');
    ctx.fillStyle = 'white'; ctx.fillRect(0, 0, canvas.width, canvas.height);
    ctx.fillStyle = '#12625b'; ctx.font = 'bold 26px sans-serif';
    ctx.fillText('Patient A   /   Fictional training record', 60, 62);
    ctx.textAlign = 'right';
    ctx.fillText(page.documentDate, 1220, 62);
    ctx.textAlign = 'left';
    ctx.fillRect(60, 88, 1160, 3);
    ctx.fillStyle = '#142e38'; ctx.font = 'bold 43px serif';
    ctx.fillText(page.documentId, 60, 157);
    ctx.font = '32px sans-serif';
    page.lines.forEach((line, i) => ctx.fillText(line, 60, 230 + i * 59, 1160));
    return { ...snapshot(canvas), documentId: page.documentId, documentDate: page.documentDate, relation: 'unknown' };
  }
  $('demo').onclick = guard(async () => {
    if (workspace.captures.length || workspace.gaps.length || source || loading || manual || ai) return;
    const { title, pages } = C.workspaceDemo();
    manual = new AbortController();
    const signal = manual.signal;
    $('cancel-demo').hidden = false;
    controls();
    $('cancel-demo').focus();
    try {
      for (const [i, page] of pages.entries()) {
        say('Reading fictional document ' + (i + 1) + ' of ' + pages.length + ' · ' + page.documentId);
        const retained = await recognise(demoPage(page), { signal, isCurrent: () => !signal.aborted, demo: true }, false);
        if (!retained) break;
      }
    } catch (error) {
      if (!signal.aborted) throw error;
    } finally {
      manual = null;
      $('cancel-demo').hidden = true;
      const count = workspace.captures.length;
      if (count) {
        workspace = call('Title', { title });
        $('title').value = title;
        if (count === pages.length) demoIds = workspace.captures.map(c => c.id);
        else gap({ documentId: title, reason: 'Demo stopped after ' + count + ' of ' + pages.length + ' documents.' });
      }
      render();
      showSource(workspace.captures.at(-1));
      say(demoIds.length ? count + ' records read. Check the original images against the text.' :
        'Demo stopped. ' + count + ' of ' + pages.length + ' documents retained.');
      if (count) go('explore', demoIds.length ? 'challenge-heading' : 'source-heading');
      else focusHeading($('demo'));
    }
  });
  $('cancel-demo').onclick = () => manual?.abort();
  for (const term of ['closure', 'weight']) {
    $('find-' + term).onclick = guard(() => {
      $('query').value = term;
      search();
      $('challenge').open = false;
      $('query').focus();
    });
  }
  for (const button of $('demo-key').querySelectorAll('[data-page]')) {
    button.onclick = () => {
      const page = workspace.captures.find(c => c.documentId === button.textContent && demoIds.includes(c.id));
      if (page) zoom(page);
    };
  }
  $('demo-question').onclick = () => {
    select(demoIds);
    $('task').value = 'question';
    $('task').onchange();
    $('question').value = C.workspaceDemo().question;
    go('ask', 'ai-heading');
  };
  $('share').onclick = guard(() => load(async () => {
    if (!navigator.mediaDevices?.getDisplayMedia) throw Error('Sharing is unavailable here. Choose or paste a screenshot.');
    const owner = generation;
    picking = true;
    controls();
    const chosen = await navigator.mediaDevices.getDisplayMedia({ video: { frameRate: 5 }, audio: false });
    if (owner !== generation) { releaseStream(chosen); return; }
    stream = chosen;
    const track = chosen.getVideoTracks()[0];
    if (!track || track.readyState === 'ended') throw Error('Sharing ended.');
    track.onended = () => { if (chosen === stream) { stop(); say('Sharing ended.'); } };
    video.srcObject = chosen;
    await video.play();
    if (owner === generation) picking = false;
    if (owner === generation) timer = setTimeout(() => tick(owner), 400);
    return video;
  }));
  function metadata() {
    const documentId = $('document').value.trim();
    if (!documentId) throw Error('Enter a document name.');
    return { documentId, documentDate: $('date').value, relation: 'unknown' };
  }
  async function recognise(input, context, automatic) {
    if (!context.demo) say('Reading locally…');
    const { data } = await pool.recognize(input.image, { signal: context.signal });
    if (!context.isCurrent()) return false;
    if (!data.text.trim() && automatic) {
      gap({ documentId: input.documentId, reason: 'No readable text in this view. Revisit it if needed.' });
      say('Blank view recorded as a gap. Reading continues.');
      return false;
    }
    workspace = C.workspaceAdd(workspace, { ...input, text: data.text, confidence: data.confidence,
      words: C.wordsFromOCR(data, input.width, input.height) });
    changed();
    if (context.demo) return true;
    render();
    if (!automatic || !pinned) showSource(workspace.captures.at(-1));
    say('View retained. Compare the text with the image below.');
    return true;
  }
  $('read').onclick = guard(async () => {
    const info = metadata();
    // Read exactly the last displayed preview even if the live video has advanced.
    checkFrame();
    manual = new AbortController();
    controls();
    const signal = manual.signal;
    try {
      const retained = await recognise({ ...snapshot(), ...info }, { signal, isCurrent: () => !signal.aborted }, false);
      if (retained) {
        if (!stream) stop();
        go('explore', 'source-heading');
      }
    } catch (error) {
      if (signal.aborted) say('Read cancelled.');
      else throw error;
    } finally {
      manual = null;
      controls();
      if (signal.aborted && source) $('read').focus();
    }
  }, 'read');
  $('cancel-read').onclick = () => manual?.abort();
  $('crop').onclick = guard(crop);
  for (const id of ['x', 'y', 'width', 'height']) $(id).oninput = () => {
    region = null;
    $('quality').textContent = 'Apply the new area to check it before reading.';
    controls();
  };
  for (const id of ['document', 'date']) $(id).oninput = () => { $('confirm').checked = false; controls(); };
  $('confirm').onchange = controls;
  $('auto').onclick = guard(() => session.start({ ...metadata(), samePatient: $('confirm').checked }));
  $('pause').onclick = guard(() => session.pause('Paused. Accepted views will finish reading.'));
  $('resume').onclick = guard(() => session.resume());
  $('document-change').onclick = guard(() => { session.stop('Document changed.'); prepare(); });
  $('stop-picker').onclick = $('stop').onclick = $('discard').onclick = () => { stop(); say('Preview closed.'); };
  document.addEventListener('visibilitychange', () => {
    if (document.hidden && session.state.mode === 'reading') session.pause('Window hidden. Revisit missed views.', true);
  });


  // No discovery on startup or import. The authenticated gateway is same-origin only.
  async function api(job, path, body) {
    job.signal.throwIfAborted();
    if (wrongSite) throw Error('Open your organisation’s Lighten bookmark to connect.');
    const limit = path === 'chat' ? 256000 : 2000000;
    const base = intranet ? intranet + '/lighten-ai/api/' : 'http://127.0.0.1:11434/api/';
    const headers = body ? { 'Content-Type': 'application/json' } : {};
    if (intranet) headers['X-Lighten-Request'] = '1';
    const response = await fetch(base + path, {
      method: body ? 'POST' : 'GET', credentials: intranet ? 'same-origin' : 'omit',
      mode: intranet ? 'same-origin' : 'cors', redirect: 'error', headers,
      referrerPolicy: 'no-referrer', cache: 'no-store', signal: job.signal,
      body: body ? JSON.stringify(body) : undefined,
    }).catch(error => {
      if (!(error instanceof TypeError) || job.signal.aborted) throw error;
      $('setup').open = true;
      if (intranet) throw Error('Can’t reach your organisation’s AI. Check your network and sign-in, then try again.');
      throw Error('Can’t reach Ollama. Check that Ollama or your tunnel is running at 127.0.0.1:11434, then try again.');
    });
    if (intranet) {
      if (response.status === 401 || response.status === 403)
        throw Error('Access denied. Sign in through your Lighten bookmark or ask IT for access.');
      if (!response.ok || response.headers.get('X-Lighten-Gateway') !== '1')
        throw Error('Your organisation’s AI service is unavailable. Try again later or contact IT.');
    }
    if (!response.ok || !response.body) throw Error('Ollama could not complete ' + path + ' (HTTP ' + response.status + '). Check local setup and model support.');
    const reader = response.body.getReader(), decoder = new TextDecoder('utf-8', { fatal: true });
    let bytes = 0, text = '';
    try {
      for (;;) {
        const { value, done } = await reader.read();
        job.signal.throwIfAborted();
        if (done) break;
        bytes += value.byteLength;
        if (bytes > limit) throw Error('Ollama response exceeded the size limit.');
        text += decoder.decode(value, { stream: true });
      }
      text += decoder.decode();
    } finally { await reader.cancel().catch(() => {}); }
    if (path === 'chat') return text;
    try { return JSON.parse(text); }
    catch { throw Error(intranet ? 'Your organisation’s AI returned an unreadable response. Contact IT.' :
      'Ollama returned an unreadable response. Check that port 11434 leads to Ollama.'); }
  }
  async function listModels(job) {
    const status = await api(job, 'status');
    const tags = await api(job, 'tags');
    try { return C.workspaceModels(status, tags); }
    catch (error) {
      if (intranet) throw Error('No verified local models are available. Ask IT to check the models and confirm cloud features are disabled.');
      throw error;
    }
  }
  async function checkModel(job, model) {
    const available = await listModels(job);
    job.signal.throwIfAborted();
    if (!available.some(m => m.name === model.name && m.digest === model.digest))
      throw Error('The installed model changed. Connect again.');
  }
  function taskInput() {
    const task = $('task').value;
    return { task, question: task === 'question' ? $('question').value : '',
      sourceIds: workspace.captures.filter(c => selected.has(c.id)).map(c => c.id) };
  }
  function requestInput() {
    return { ...modelInfo, contextSize: Number($('context').value),
      replyTokens: Number($('reply-limit').value), ...taskInput() };
  }
  // Local validation only. Never use typing or a change of source as permission
  // to contact the service. Run still rechecks the service and the final body.
  function tokens(count) {
    return count % 1024 === 0 ? (count / 1024) + 'K' : count.toLocaleString();
  }
  function checkFit() {
    clearTimeout(fitTimer);
    plan = null;
    modelBlocked = true;
    if (!modelInfo || step !== 'ask') return;
    try {
      plan = call('Plan', requestInput());
      const { limit, replyLimit, contextSize, replyTokens, issue } = plan;
      for (const option of $('context').options) option.disabled = Number(option.value) > limit;
      for (const option of $('reply-limit').options) option.disabled = Number(option.value) > replyLimit;
      $('model-status').textContent = limit ? 'Cloud disabled · Up to ' + tokens(limit) + ' context in Lighten.' : '';
      const auto = $('context').value === '0' && $('reply-limit').value === '0';
      $('fit').textContent = issue || (auto ? 'Auto · ' : '') + tokens(contextSize) + ' context · Up to ' + tokens(replyTokens) + ' reply tokens';
      modelBlocked = !!issue;
    } catch (error) { $('fit').textContent = error.message; }
    $('fit').classList.toggle('blocked', modelBlocked);
  }
  function updateRunLabel() {
    const views = selected.size + (selected.size === 1 ? ' view' : ' views');
    const task = $('task').value;
    $('run').textContent = task === 'summary' ? 'Summarise ' + views :
      task === 'key_points' ? 'Extract key points from ' + views : 'Ask about ' + views;
  }
  function updateTask() {
    updateRunLabel();
    $('question-label').hidden = $('task').value !== 'question';
    checkFit();
    controls();
  }
  $('task').onchange = $('context').onchange = $('reply-limit').onchange = () => { clearError(); updateTask(); };
  $('question').oninput = () => {
    clearError();
    clearTimeout(fitTimer);
    modelBlocked = true;
    $('fit').textContent = '';
    controls();
    fitTimer = setTimeout(updateTask, 200);
  };
  function clearModels() {
    clearTimeout(fitTimer);
    modelInfo = null;
    modelBlocked = true;
    models = [];
    authorised = false;
    $('advanced').open = false;
    $('model').replaceChildren(new Option('Connect first', ''));
    $('model-status').textContent = $('fit').textContent = '';
  }
  function cancelAI() {
    ai?.abort();
    ai = null;
    if (!modelInfo) clearModels();
    $('ai-status').textContent = 'Task cancelled.';
    controls();
  }
  function disconnect() {
    cancelAI();
    clearModels();
    $('ai-status').textContent = '';
    controls();
  }
  function clearPrompt() {
    handoff = null;
    $('prompt').value = $('reply').value = '';
    controls();
  }
  $('prepare').onclick = guard(() => {
    handoff = call('Handoff', taskInput());
    $('prompt').value = handoff.body.text;
    controls();
    $('select-prompt').focus();
  }, 'prepare');
  $('select-prompt').onclick = () => $('prompt').select();
  $('discard-prompt').onclick = () => { clearError(); clearPrompt(); $('prepare').focus(); };
  $('import').onclick = guard(() => {
    workspace = call('Receive', { request: handoff, serialized: $('reply').value });
    changed();
    render();
    $('ai-status').textContent = 'Manual draft ready below. Verify each claim.';
    focusHeading($('answers-heading'));
  }, 'import');

  function withAI(action) {
    const run = action === 'run';
    return guard(async () => {
      if (ai) return;
      if (action === 'connect') {
        if (wrongSite || $('connect').disabled || step !== 'ask') return;
        authorised = true;
      }
      if (!authorised) throw Error('Connect to your approved Ollama service first.');
      const job = new AbortController();
      let verified = false;
      if (!run) {
        modelInfo = null;
        modelBlocked = true;
        $('model-status').textContent = $('fit').textContent = '';
        $('context').selectedIndex = $('reply-limit').selectedIndex = 0;
      }
      ai = job;
      controls();
      const preview = plan;
      let deadline = setTimeout(() => job.abort(), 15000);
      $('ai-status').textContent = intranet ? 'Checking your organisation’s AI…' : 'Checking local Ollama…';
      try {
        if (action === 'connect') {
          const available = await listModels(job);
          job.signal.throwIfAborted();
          models = available;
          const prompt = new Option('Select an installed model', '', true, true);
          prompt.disabled = true;
          $('model').replaceChildren(prompt, ...models.map(m => new Option(m.name, m.name)));
          $('ai-status').textContent = '';
          return;
        }
        const model = models.find(m => m.name === $('model').value);
        if (!model) throw Error('Choose an installed model.');
        const details = await api(job, 'show', { model: model.name });
        await checkModel(job, model);
        verified = true;
        modelInfo = { model, details };
        checkFit();
        if (!run) {
          $('ai-status').textContent = '';
          return;
        }
        if (modelBlocked) throw Error($('fit').textContent || 'Check the selected model and limits.');
        if (plan.contextSize !== preview?.contextSize || plan.replyTokens !== preview?.replyTokens) {
          $('advanced').open = true;
          throw Error('Model limits changed. Check the updated sizes before running again.');
        }
        const request = call('Request', requestInput());
        clearTimeout(deadline);
        deadline = setTimeout(() => job.abort(), plan.waitSeconds * 1000);
        $('ai-status').textContent = 'Waiting for ' + model.name + '…';
        const serialized = await api(job, 'chat', request.body);
        clearTimeout(deadline);
        deadline = setTimeout(() => job.abort(), 15000);
        verified = false;
        await checkModel(job, model);
        verified = true;
        workspace = call('Receive', { request, serialized, gateway: intranet });
        changed();
        render();
        $('ai-status').textContent = 'Draft ready. Check the quotations against the images.';
        focusHeading($('answers-heading'));
      } catch (error) {
        if (job !== ai) return;
        $('ai-status').textContent = '';
        if (!verified) clearModels();
        if (job.signal.aborted) throw Error('Ollama timed out. Try fewer views or a smaller model.');
        throw error;
      } finally {
        clearTimeout(deadline);
        if (job === ai) {
          ai = null;
          controls();
          if (!run && models.length) $('model').focus();
        }
      }
    }, run ? 'run' : 'connect');
  }
  $('connect').onclick = withAI('connect');
  $('model').onchange = withAI('model');
  $('run').onclick = withAI('run');
  $('cancel-ai').onclick = () => {
    cancelAI();
    const retry = models.length ? $('model') : $('connect');
    ($('run').disabled ? retry : $('run')).focus();
  };
  $('disconnect').onclick = () => {
    clearError();
    disconnect();
    (selected.size ? $('connect') : $('ask-all')).focus();
  };
  function canClose() {
    return !(source || dirty || ai || handoff || loading) || confirm('Close this workspace and cancel outstanding work? Check your download first. Unsaved changes will be lost.');
  }
  function replace(next) {
    disconnect();
    stop();
    workspace = next;
    dirty = false;
    pinned = false;
    $('answers').replaceChildren();
    demoIds = [];
    $('challenge').open = true;
    $('demo-key').open = false;
    clearPrompt();
    $('manual').open = false;
    $('saved-row').hidden = true;
    $('saved').checked = false;
    selected.clear();
    $('query').value = $('question').value = '';
    $('title').value = next.title;
    $('task').selectedIndex = $('context').selectedIndex = $('reply-limit').selectedIndex = 0;
    $('task').onchange();
    $('gaps').open = $('review-selection').open = $('preview-text').open = $('setup').open = $('advanced').open = false;
    $('error').hidden = true;
    $('error').textContent = '';
    render();
    showSource(next.captures.at(-1));
    go(next.captures.length ? 'explore' : 'collect');
    say('');
  }
  async function resetWorkspace() {
    stop();
    loading = true;
    controls();
    disconnect();
    try {
      await pool.stop();
      C.reset();
      replace(C.workspaceNew());
    } finally { loading = false; controls(); }
  }
  $('new').onclick = guard(async () => {
    if (canClose()) await resetWorkspace();
  });
  $('open').onchange = guard(async event => {
    const file = event.target.files[0];
    $('open').value = '';
    if (!file || !canClose()) return;
    if (file.size > 160000000) throw Error('Workspace file exceeds 160 MB.');
    const owner = ++generation;
    loading = true;
    controls();
    try {
      const saved = JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(await file.arrayBuffer()));
      if (owner !== generation) return;
      if (saved?.schema !== 'lighten-workspace/1' || !Array.isArray(saved.captures) || saved.captures.length > 80)
        throw Error('Choose a Lighten workspace file. Open audit cases under NCHDA example.');
      // Reject oversized metadata before it reaches the bounded WASM arena.
      const metadata = { ...saved, captures: saved.captures.map(c => ({ ...c, image: '' })) };
      if (new TextEncoder().encode(JSON.stringify(metadata)).length > 20000000)
        throw Error('Workspace metadata exceeds 20 MB.');
      for (const c of saved.captures) {
        if (typeof c?.image !== 'string' || c.image.length > 16000000 || !/^data:image\/(png|jpeg|webp);base64,/.test(c.image))
          throw Error('Invalid saved image.');
        if (!Number.isSafeInteger(c.width) || !Number.isSafeInteger(c.height) || C.captureDimensions(c.width, c.height).resized)
          throw Error('Invalid saved image dimensions.');
        await readImage(c.image, c);
        if (owner !== generation) return;
      }
      replace(C.workspaceRestore(saved));
    } finally { if (owner === generation) { loading = false; controls(); } }
  });
  mode.value = 'workspace';
  mode.onchange = async () => {
    if (mode.value === 'audit') {
      if (!canClose()) { mode.value = 'workspace'; return; }
      try { await resetWorkspace(); }
      catch (error) { mode.value = 'workspace'; fail(error); return; }
      panel.hidden = true;
      audit.hidden = false;
    } else {
      if (auditActive()) {
        mode.value = 'audit';
        alert('Close your open case before returning to the document workspace.');
        return;
      }
      audit.hidden = true;
      panel.hidden = false;
    }
  };
  addEventListener('beforeunload', event => {
    if (!panel.hidden && (dirty || source || manual || ai || handoff)) { event.preventDefault(); event.returnValue = ''; }
  });
  addEventListener('pagehide', () => { if (!panel.hidden) { disconnect(); stop(); } });
  replace(workspace);
} };
