/* Development browser harness, embedded only in reports/local/browser-check.html.
 * Uses the actual WASM module, DOM, native image decoder and embedded OCR.
 * Downloads are inspected as Blobs; OS save dialogs and the real window picker
 * still require manual verification. No network or Node runtime is used.
 */
(async function () {
  'use strict';
  const result = document.createElement('pre');
  result.id = 'browser-result'; result.dataset.status = 'running';
  result.setAttribute('role', 'status'); document.body.prepend(result);
  const findings = [], C = LightenCore, dictionary = LightenAssets.dictionary;
  const harnessRevision = '2027-01-01.1';
  const report = {
    schema: 'lighten-browser-report/1', startedAt: new Date().toISOString(),
    harnessRevision,
    app: globalThis.LightenTestBuild || null,
    build: LightenAssets.build, dictionarySha256: dictionary.sha256,
    environment: environment(),
    functional: { status: 'running', checks: findings, error: null },
    timing: { status: 'not_run' }, manualChecks: {}, operatorNotes: '',
  };
  const $ = id => document.getElementById(id);
  const assert = (ok, message) => { if (!ok) throw Error(message); };
  const event = () => ({ preventDefault() {} });
  const click = async id => { assert(!$(id).disabled, id + ' is disabled'); await $(id).onclick(event()); };
  const submit = (id, submitter) => $(id).onsubmit({ ...event(), submitter: submitter ? $(submitter) : null });
  const progress = stage => {
    report.functional.activeStage = stage; renderResult('RUNNING: ' + stage);
    if (globalThis.LightenAutomatedCheck) console.info('LIGHTEN_BROWSER_STAGE:' + JSON.stringify(stage));
  };
  const stage = async (name, action) => {
    progress(name);
    return withTimeout(Promise.resolve().then(action), name);
  };
  const passed = message => { findings.push(message); delete report.functional.activeStage; renderResult(); };
  renderResult('RUNNING: starting checks');
  const downloads = [], blobs = new Map();
  let lastDownloadName = '';
  const createURL = URL.createObjectURL.bind(URL), anchorClick = HTMLAnchorElement.prototype.click;
  const downloadReport = document.createElement('button');
  downloadReport.id = 'download-browser-report'; downloadReport.type = 'button';
  downloadReport.textContent = 'Download test report'; result.after(downloadReport);
  downloadReport.onclick = () => {
    report.environmentAtDownload = environment(); publish();
    const url = createURL(new Blob([JSON.stringify(report, null, 2)], { type: 'application/json' }));
    const link = document.createElement('a'); link.href = url; link.download = 'lighten-browser-report.json';
    document.body.append(link);
    // This control must work while functional tests intercept app downloads.
    anchorClick.call(link); link.remove(); setTimeout(() => URL.revokeObjectURL(url), 3000);
  };
  URL.createObjectURL = blob => { const url = createURL(blob); blobs.set(url, blob); return url; };
  HTMLAnchorElement.prototype.click = function () {
    if (this.download && blobs.has(this.href)) {
      lastDownloadName = this.download;
      downloads.push(blobs.get(this.href));
    } else anchorClick.call(this);
  };
  const newCase = async (reference = 'SYN-BROWSER') => {
    if (!$('reset').disabled && !$('case-info').hidden && $('case-info').textContent) await click('reset');
    $('start-options').open = true;
    $('reference').value = reference; $('procedure-date').value = '2025-04-29';
    await submit('case-form');
    assert($('error-summary').hidden, $('error-summary').textContent);
  };
  const imageURL = (lines, width = 1200, height = 720) => {
    const canvas = document.createElement('canvas'); canvas.width = width; canvas.height = height;
    const ctx = canvas.getContext('2d'); ctx.fillStyle = 'white'; ctx.fillRect(0, 0, width, height);
    ctx.fillStyle = 'black'; ctx.font = '28px sans-serif';
    lines.forEach((line, index) => ctx.fillText(line, 35, 65 + index * 65));
    return canvas.toDataURL('image/png');
  };
  const imageFile = url => {
    const bytes = Uint8Array.from(atob(url.split(',')[1]), c => c.charCodeAt(0));
    return new File([bytes], 'fictional.png', { type: 'image/png' });
  };
  const upload = url => $('image-file').onchange({ target: { files: [imageFile(url)] } });
  const read = async (lines, documentId) => {
    if (!$('review-panel').hidden) await click('add-more');
    await upload(imageURL(lines));
    assert($('step-review').disabled && $('go-review').disabled && $('step-finish').disabled,
      'A pending screenshot could be skipped during collection');
    $('document-id').value = documentId; $('document-date').value = '2025-04-29';
    $('relation').value = 'procedure'; $('same-patient').checked = true;
    await submit('capture-form');
    assert($('error-summary').hidden, $('error-summary').textContent);
    assert($('stay-capture').checked && !$('capture-panel').hidden && $('step-finish').disabled,
      'A normal manual read should stay in collection until the reviewer finishes reading');
    await click('go-review');
    assert(!$('review-panel').hidden, 'OCR did not reach review');
  };
  const openField = label => {
    $('review-tools').open = true;
    $('field-navigation').open = true;
    const button = [...document.querySelectorAll('button')].find(node => node.getAttribute('aria-label') === label);
    assert(button, 'Missing field control ' + label); button.click();
  };
  const chooseProposal = value => {
    const option = [...$('proposal-rows').querySelectorAll('.proposal-option')].find(input => input.value === value);
    assert(option, 'Missing evidence-linked proposal ' + value);
    option.click();
    return option;
  };
  const sourceWordingButton = (candidateId, selected = false) => {
    const control = [...document.querySelectorAll(selected ? '.use-selected-wording' : '.use-source-wording')]
      .find(button => button.dataset.candidateId === candidateId);
    assert(control, 'Missing source-wording action for candidate ' + candidateId);
    return control;
  };
  const selectQuoteRange = (quote, start, end) => {
    const walker = document.createTreeWalker(quote, NodeFilter.SHOW_TEXT);
    let node, position = 0, first, last;
    while ((node = walker.nextNode())) {
      const next = position + node.textContent.length;
      if (!first && start >= position && start < next) first = { node, offset: start - position };
      if (end > position && end <= next) { last = { node, offset: end - position }; break; }
      position = next;
    }
    assert(first && last, 'Synthetic selection lies outside the rendered quote');
    const range = document.createRange();
    range.setStart(first.node, first.offset); range.setEnd(last.node, last.offset);
    const selection = window.getSelection(); selection.removeAllRanges(); selection.addRange(range);
  };
  // Tests intentionally replace synthetic cases without interactive confirmation.
  const originalConfirm = window.confirm; window.confirm = () => true;
  try {
    assert($('theme').value === 'dark' && getComputedStyle(document.documentElement).colorScheme === 'dark',
      'A fresh app must start in dark theme');
    const luminance = color => {
      const channels = color.match(/[\d.]+/g).slice(0, 3).map(value => {
        const channel = Number(value) / 255;
        return channel <= 0.04045 ? channel / 12.92 : ((channel + 0.055) / 1.055) ** 2.4;
      });
      return channels[0] * 0.2126 + channels[1] * 0.7152 + channels[2] * 0.0722;
    };
    for (const theme of ['light', 'dark']) {
      $('theme').value = theme; $('theme').dispatchEvent(new Event('change'));
      assert(getComputedStyle(document.documentElement).colorScheme === theme, 'Native controls did not switch theme');
      const control = getComputedStyle($('theme'));
      const border = luminance(control.borderTopColor), fill = luminance(control.backgroundColor);
      assert((Math.max(border, fill) + 0.05) / (Math.min(border, fill) + 0.05) >= 3,
        theme + ' theme has an indistinct control boundary');
      for (const selector of ['body', '.card', '.privacy', '.muted', '.error', 'input', 'select', 'textarea',
        'button.primary', '.file-button.primary', '.reader-sample', '.reader-sample .eyebrow',
        '.reader-steps button[aria-current]', '.reader-steps button[aria-current] span', 'button.quiet',
        '#correction-check', 'dialog', '.steps button[aria-current] span']) {
        const node = document.querySelector(selector), style = getComputedStyle(node);
        let parent = node, background = style.backgroundColor;
        while (background === 'rgba(0, 0, 0, 0)' && parent.parentElement) {
          parent = parent.parentElement; background = getComputedStyle(parent).backgroundColor;
        }
        const ink = luminance(style.color), paper = luminance(background);
        assert((Math.max(ink, paper) + 0.05) / (Math.min(ink, paper) + 0.05) >= 4.5,
          theme + ' theme has low text contrast for ' + selector);
      }
    }
    passed('Dark default and both themes render native controls, text, warnings, errors and dialogs with checked text contrast');
    assert(await withTimeout(Promise.resolve('ready'), 'resolved test operation') === 'ready', 'A completed wait lost its result');
    let waitError;
    try { await withTimeout(new Promise(() => {}), 'synthetic stalled media', 1); }
    catch (error) { waitError = error; }
    assert(waitError?.message === 'Timed out: synthetic stalled media', 'A stalled wait did not identify its stage');
    assert(warmP95([]) === null && warmP95([{ elapsedMs: 100000 }]) === null, 'Missing warm samples produced a percentile');
    const percentileSamples = [{ elapsedMs: 100000 }, ...Array.from({ length: 20 }, (_, index) => ({ elapsedMs: 20 - index }))];
    assert(warmP95(percentileSamples) === 19 && percentileSamples[1].elapsedMs === 20, 'Warm p95 must exclude the cold read and preserve sample order');
    const unicodeReport = { note: 'Fictional report — α', functional: { status: 'running' } };
    assert(JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(encodeReport(unicodeReport)), character => character.charCodeAt(0)))).note === unicodeReport.note, 'Report encoding lost Unicode');
    passed('Report encoding preserves Unicode; warm p95 excludes cold reads and requires warm samples');
    assert(WebAssembly.Module.imports(new WebAssembly.Module(Uint8Array.from(atob(LightenAssets.engineWasm), c => c.charCodeAt(0)))).length === 0, 'Engine unexpectedly imports host services');

    assert(!$('workspace-app').hidden && $('audit-app').hidden, 'Reader must open without an audit case');
    assert(!$('ws-collect').hidden && $('ws-sources').hidden && $('ws-ai').hidden &&
      $('ws-explore-step').disabled && $('ws-ask-step').disabled, 'Empty workspace exposed later steps');
    const nativeFetch = window.fetch;
    let chatCount = 0, cloudDisabled = false, stall = false, blocked = false, malformed = false, truncated = false;
    const localModel = {name:'reader:4b', digest:'b'.repeat(64), size:4000000000, details:{format:'gguf'}};
    const routes = [];
    let demoSummary = null, changedLimit = false;
    window.fetch = async (url, options) => {
      assert(url.startsWith('http://127.0.0.1:11434/api/') && options.redirect === 'error' && options.credentials === 'omit', 'Unexpected request destination');
      const route = url.split('/').at(-1);
      routes.push(route);
      if (blocked) throw new TypeError('Blocked by browser');
      if (malformed) return new Response('Invalid service response');
      if (stall) return new Promise((_, reject) => options.signal.addEventListener('abort', () => reject(options.signal.reason)));
      if (route === 'status') return Response.json({cloud:{disabled:cloudDisabled}});
      if (route === 'tags') return Response.json({models:[localModel, ...['embedding','tiny','large-template','compact','oversized'].map(name => ({...localModel,name}))]});
      if (route === 'show') {
        const {model} = JSON.parse(options.body);
        assert(Object.keys(JSON.parse(options.body)).length === 1, 'Model check leaked extra data');
        const contexts = {tiny:4096, compact:16384, 'large-template':65536, oversized:32768};
        const contextLength = contexts[model] || (changedLimit ? 16384 : 262144);
        return Response.json({details:localModel.details, capabilities:[model === 'embedding' ? 'embedding' : 'completion'],
          template:['large-template','oversized'].includes(model) ? 'x'.repeat(34000) : '',
          model_info:{'general.architecture':'test', 'test.context_length':contextLength, 'vision.context_length':524288}});
      }
      assert(route === 'chat', 'Unexpected service call');
      const body = JSON.parse(options.body), prompt = JSON.parse(body.messages[1].content);
      if (demoSummary) {
        assert(prompt.task === 'summary' && prompt.question === '' && !options.body.includes(demoSummary.question) &&
          JSON.stringify(prompt.sources) === JSON.stringify(demoSummary.sources), 'Summary changed the twelve views or sent the prepared question');
        assert(body.options.num_ctx === 65536 && body.options.num_predict === 16384 && !options.body.includes('data:image'),
          'Unexpected demo budget or images in the request');
        const citation = {sourceId:prompt.sources[3].sourceId, quote:'17 September 2024'};
        const content = JSON.stringify({claims:[{text:'Patch closure date',citations:[citation]}],limitations:''});
        return Response.json({model:body.model, done:true, done_reason:'stop', message:{role:'assistant',content}});
      }
      assert(prompt.sources.length === 1 && !options.body.includes('data:image') && !options.body.includes('private second view') &&
        !body.tools && body.stream === false && body.format.type === 'object', 'AI sent unselected data, images or tools');
      const budget = body.options.num_predict;
      assert(budget === 32768 && body.options.num_ctx === 131072 &&
        $('ws-fit').textContent.includes('128K context') && $('ws-fit').textContent.includes('32K reply tokens'),
        'Displayed reply allowance did not match the request');
      if (truncated) return Response.json({model:body.model, done:true, done_reason:'length',
        message:{role:'assistant',content:'{"claims":[],"limitations":"Incomplete draft"}'}});
      chatCount++;
      if (chatCount === 3) localModel.digest = 'c'.repeat(64);
      const quote = chatCount === 1 ? 'missing text that cannot be cited' : '15 April 2024';
      const content = JSON.stringify({claims:[{text:'Draft <script> text', citations:[{sourceId:prompt.sources[0].sourceId,quote}]}],limitations:''});
      return Response.json({model:body.model, done:true, done_reason:'stop', message:{role:'assistant',content}});
    };
    try {
      progress('Workspace: twelve fictional patient records with real OCR');
      const interrupted = click('ws-demo');
      await click('ws-cancel-demo');
      await interrupted;
      assert(!$('ws-demo').disabled && $('ws-sources').hidden && $('ws-challenge').hidden, 'Demo cancellation left an active reader');
      await click('ws-demo');
      assert($('ws-error').hidden && !$('ws-challenge').hidden && $('ws-source-list').children.length === 12 &&
        document.activeElement === $('ws-challenge-heading'), 'Patient demo failed: ' + $('ws-error').textContent);
      await click('ws-save');
      const patient = JSON.parse(await downloads.pop().text());
      const tokens = [
        ['cancelled','15 April 2024','not inserted','No device'], ['childhood wheeze','resolved','Possible ventricular'],
        ['46.2 kg','158 cm'], ['patch closure','17 September 2024','No catheter'],
        ['atrial septal defect','14 mm','ventricular septal defect was ruled out'], ['21 September 2024','17 September'],
        ['42.6 kg','46.2 kg','158 cm'], ['arrhythmia is suspected','No monitor result'],
        ['did not go ahead','patch repair'], ['Day two','oxygen was stopped'],
        ['No residual shunt'], ['booked for 15 April 2024'],
      ];
      assert(patient.captures.length === tokens.length && !patient.gaps.length, 'Incomplete patient demo');
      for (const [i, c] of patient.captures.entries()) {
        assert(tokens[i].every(token => c.text.includes(token)) && c.words.length && c.documentDate && c.image.startsWith('data:image/png'),
          'Missing critical OCR on ' + c.documentId + ' — ' + c.text);
      }
      $('ws-demo-key').open = true;
      const links = [...$('ws-demo-key').querySelectorAll('[data-page]')];
      assert(new Set(links.map(b => b.textContent)).size === patient.captures.length, 'Answer key missed a source');
      for (const button of links) {
        button.click();
        const page = patient.captures.find(c => c.documentId === button.textContent);
        assert(page && $('ws-zoom').open && $('ws-pan').querySelector('img').src === page.image &&
          $('ws-zoom-heading').textContent.includes(page.documentDate), 'Answer key opened the wrong source');
        const closed = new Promise(resolve => $('ws-zoom').addEventListener('close', resolve, {once:true}));
        $('ws-zoom').close();
        await closed;
      }
      $('ws-demo-key').open = false;
      await click('ws-find-weight');
      const results = $('ws-source-list');
      assert(!$('ws-challenge').open && document.activeElement === $('ws-query') &&
        $('ws-challenge-heading').checkVisibility(), 'Guided search hid the question or lost search focus');
      assert(results.children.length === 2 && results.textContent.includes('46.2 kg') && results.textContent.includes('42.6 kg'),
        'Missing weight conflict or clipped measurement');
      $('ws-challenge-heading').click();
      assert($('ws-challenge').open && $('ws-find-closure').checkVisibility(), 'Case guide did not reopen');
      await click('ws-find-closure');
      assert(results.children.length === 6 && $('ws-query').value === 'closure' &&
        ['cancelled', 'booked', 'completed'].every(word => results.textContent.includes(word)), 'Procedure search lost the change of plan');
      const operation = [...results.querySelectorAll('button')].find(b => b.textContent.includes('Operation note'));
      assert(operation.textContent.includes('17 September 2024') && operation.querySelector('mark')?.textContent === 'closure',
        'Operation excerpt lost the complete date or match');
      passed('The fictional timeline opens all twelve original pages and searches reveal both weights and the cancelled and completed procedures');
      $('ws-challenge-heading').click();
      await click('ws-demo-question');
      assert(!$('ws-ai').hidden && $('ws-sources').hidden && $('ws-question').value.includes('timeline') && $('ws-selection').textContent.includes('6 hidden') &&
        $('ws-run').disabled && !routes.length, 'Demo changed network or selection without consent');
      assert($('ws-run-scope').textContent.includes('6 hidden') && $('ws-manual-scope').textContent.includes('6 hidden'), 'Missing hidden source warning');
      const scopes = ['ws-selection', 'ws-ai-scope', 'ws-run-scope', 'ws-manual-scope'].map($);
      assert(scopes.every(p => p.classList.contains('hidden-selection') && p.textContent.includes('including 6 hidden by search')) &&
        $('ws-prepare').getAttribute('aria-describedby') === 'ws-manual-scope', 'Hidden selection was not highlighted across both handoffs');
      $('ws-manual').open = true;
      await click('ws-prepare');
      const patientInput = JSON.parse($('ws-prompt').value.split('\n').at(-1));
      assert(patientInput.sources.length === 12 && !$('ws-prompt').value.includes('two digits reversed') && patientInput.sources.every((s, i) => s.text === patient.captures[i].text) &&
        !routes.length, 'Demo sent wrong source text or connected automatically');
      await click('ws-discard-prompt');
      await click('ws-edit-selection');
      await click('ws-select-matches');
      assert(scopes.every(p => !p.classList.contains('hidden-selection') && !p.textContent.includes('hidden')),
        'Narrowing the selection left an obsolete warning');
      await click('ws-ask-selected');
      await click('ws-prepare');
      assert(!$('ws-prompt').value.includes('Admission correction') && !$('ws-prompt').value.includes('42.6 kg') &&
        $('ws-included').children.length === 6 && !routes.length, 'Filtered-out correction was included or connection made');
      await click('ws-discard-prompt');
      await click('ws-explore-step');
      await click('ws-demo-question');
      $('ws-task').value = 'summary';
      $('ws-task').onchange();
      assert($('ws-question-label').hidden && $('ws-included').children.length === 12 && !routes.length,
        'Switching tasks lost the twelve views or contacted the model');
      demoSummary = patientInput;
      cloudDisabled = true;
      assert(!$('ws-connect').disabled && $('ws-model').disabled && $('ws-send').hidden &&
        $('ws-connect').getAttribute('aria-describedby') === 'ws-transfer', 'Connect did not clearly request authorisation');
      await click('ws-connect');
      assert(routes.join() === 'status,tags' && document.activeElement === $('ws-model') &&
        !$('ws-model').value && $('ws-run').disabled && $('ws-send').hidden,
        'Connection chose a model or sent text before the user selected it');
      $('ws-model').value = 'large-template';
      await $('ws-model').onchange();
      const contextWindow = $('ws-context'), replyLimit = $('ws-reply-limit');
      assert($('ws-run').checkVisibility() && $('ws-run').textContent === 'Summarise 12 views' &&
        $('ws-run-scope').checkVisibility() && !$('ws-advanced').open && !routes.includes('chat'),
        'Summarise must show its count and source warning before sending');
      assert(contextWindow.value === '0' && replyLimit.value === '0' && !$('ws-run').disabled &&
        $('ws-fit').textContent.includes('Auto · 64K context') && $('ws-fit').textContent.includes('16K reply tokens'),
        'Auto failed to expand for the whole demo: ' + $('ws-fit').textContent);
      assert(contextWindow.options[3].disabled && contextWindow.options[4].disabled && replyLimit.options[2].disabled,
        'An unsupported window or reply option was enabled');
      contextWindow.value = '32768';
      contextWindow.onchange();
      assert($('ws-run').disabled && $('ws-fit').textContent.includes('larger context'), 'Insufficient context was not explained');
      contextWindow.value = '0';
      contextWindow.onchange();
      await click('ws-run');
      assert($('ws-error').hidden && $('ws-answers').querySelector('h4')?.textContent === 'Summary' &&
        $('ws-answers').textContent.includes('12 of 12') && routes.filter(route => route === 'chat').length === 1,
        'Patient summary failed: ' + $('ws-error').textContent);
      passed('Switching the prepared question to Summary sends all twelve OCR texts once, without the hidden question');
      demoSummary = null;
      cloudDisabled = false;
      routes.length = 0;
      await click('ws-new');
      assert($('ws-challenge').hidden && !$('ws-question').value, 'New workspace kept demo state');
      passed('Patient demo cancels, OCRs twelve dated records including conflicting weights, searches and prepares a scoped question offline');
      const memoFile = imageFile(patient.captures[0].image);
      const previewMemo = () => $('ws-file').onchange({target:{files:[memoFile]}});
      progress('Workspace: real memo OCR and local search');
      await previewMemo();
      await click('ws-read');
      const memo = $('ws-text').textContent;
      assert(document.activeElement === $('ws-source-heading'), 'Manual OCR did not focus the result');
      await click('ws-use-view');
      assert(!$('ws-ai').hidden && document.activeElement === $('ws-ai-heading') &&
        $('ws-source-list').querySelector('input').checked && !routes.length, 'Selecting the current view must open AI without connecting');
      assert($('ws-error').hidden && ['15 April 2024', 'No device', 'not inserted'].every(token => memo.includes(token)), 'Memo OCR lost key tokens: ' + $('ws-error').textContent + memo);
      await click('ws-explore-step');
      $('ws-query').value = 'NOT inserted';
      await $('ws-query').oninput();
      $('ws-source-list').querySelector('button').click();
      assert($('ws-text').querySelector('mark')?.textContent === 'not inserted', 'Search did not display matching text');
      await click('ws-select-matches');
      await click('ws-collect-step');
      await previewMemo();
      $('ws-document').value = 'private second view';
      await click('ws-read');
      assert(!routes.length && $('ws-source-list').children.length === 2, 'Unexpected discovery or missing repeated source');
      await click('ws-export');
      const exported = await downloads.pop().text();
      assert(exported.includes(memo) && exported.includes('private second view'), 'Text export omitted source context');
      passed('General reader recognises numbers, date and negation in a fictional memo, searches and exports both views offline');
      await click('ws-select-all');
      $('ws-query').value = 'private second view';
      await $('ws-query').oninput();
      await click('ws-ask-selected');
      assert($('ws-included').children.length === 2 && $('ws-run-scope').textContent.includes('1 hidden') &&
        !$('ws-ai').hidden && !routes.length, 'Ask lost selection, hidden count or consent');
      await click('ws-edit-selection');
      await click('ws-select-none');
      assert(document.activeElement === $('ws-select-matches') &&
        $('ws-query').value === 'private second view' && $('ws-included').children.length === 0 &&
        $('ws-ask-selected').disabled && !$('ws-selection').classList.contains('hidden-selection'),
        'Clear selection lost focus, changed the search or retained hidden views');
      passed('The case guide folds away on search and selection warnings track visible and hidden sources');
      $('ws-query').value = ''; await $('ws-query').oninput();
      $('ws-source-list').querySelector('input').click();
      await click('ws-ask-selected');
      assert($('ws-included').children.length === 1 && !$('ws-payload').textContent.includes('private second view'), 'Selection did not narrow');
      assert($('ws-connect').checkVisibility() && $('ws-task').value === 'summary', 'Summary was not the default');
      blocked = true;
      await click('ws-connect');
      assert(document.activeElement === $('ws-connect') && $('ws-error').textContent.includes('127.0.0.1:11434') &&
        $('ws-setup').open && $('ws-file-help').checkVisibility() === (location.protocol === 'file:') &&
        $('ws-included').children.length === 1 && !chatCount, 'Blocked connection lost recovery path or selection');
      blocked = false;
      malformed = true;
      $('ws-setup').open = false;
      await click('ws-connect');
      assert($('ws-error').textContent.includes('unreadable response') && !$('ws-setup').open && !chatCount,
        'A malformed reply was mistaken for a blocked connection');
      malformed = false;
      await click('ws-connect');
      assert(!$('ws-error').hidden && $('ws-run').disabled && chatCount === 0, 'Cloud-enabled server was trusted');
      assert(document.activeElement === $('ws-connect') && $('ws-connect-error').contains($('ws-error')), 'Connection error stranded focus');
      cloudDisabled = true;
      await click('ws-connect');
      const countAfterConnect = routes.length;
      await click('ws-disconnect');
      assert($('ws-model').disabled && $('ws-run').disabled && $('ws-send').hidden &&
        document.activeElement === $('ws-connect') && routes.length === countAfterConnect, 'Disconnect retained a model or made a request');
      await click('ws-connect');
      for (const name of ['embedding', 'tiny', 'oversized']) {
        $('ws-model').value = name;
        await $('ws-model').onchange();
        assert($('ws-run').disabled && $('ws-fit').textContent && !chatCount, 'Incompatible model enabled Run: ' + name);
      }
      $('ws-model').value = 'compact';
      await $('ws-model').onchange();
      assert($('ws-run').textContent === 'Summarise 1 view', 'Wrong count in the summary action');
      assert(!$('ws-run').disabled && $('ws-fit').textContent.includes('Auto · 16K context') &&
        [...contextWindow.options, ...replyLimit.options].every(option => option.disabled === (option.value !== '0')),
        'A smaller model lost Auto or advertised unsupported settings');
      $('ws-model').value = localModel.name;
      await $('ws-model').onchange();
      assert(contextWindow.value === '0' && replyLimit.value === '0' && $('ws-fit').textContent.includes('Auto · 32K context') &&
        !contextWindow.options[4].disabled && !replyLimit.options[2].disabled, 'Modern model limits missing');
      changedLimit = true;
      await click('ws-run');
      assert(!routes.includes('chat') && $('ws-error').textContent.includes('limits changed'),
        'Changed model limits were used without showing the new preview');
      assert($('ws-advanced').open && $('ws-run').getAttribute('aria-describedby') === 'ws-error ws-run-scope', 'A retry hid the source description');
      changedLimit = false;
      await $('ws-model').onchange();
      assert($('ws-run').getAttribute('aria-describedby') === 'ws-run-scope', 'Clearing the error lost the source description');
      const calls = routes.length;
      replyLimit.value = '32768';
      replyLimit.onchange();
      assert($('ws-fit').textContent.includes('64K context'), 'Auto did not accommodate the requested reply');
      contextWindow.value = '32768';
      contextWindow.onchange();
      assert($('ws-run').disabled && replyLimit.value === '32768', 'Fixed reply was silently reduced');
      contextWindow.value = '131072';
      contextWindow.onchange();
      assert(!$('ws-run').disabled && !chatCount && calls === routes.length, 'A local preview made a request or blocked a valid preset');
      passed('Auto respects smaller models, grows for selected sources and refuses incompatible or changed settings before sending');
      passed('Ask shows exact scope, preserves consent and checks completion, context and payload fit before chat');
      truncated = true;
      await click('ws-run');
      assert($('ws-error').textContent.includes('length limit') && document.activeElement === $('ws-run') &&
        !$('ws-run').disabled && !$('ws-answers').children.length && $('ws-included').children.length === 1,
        'A length-limited reply was accepted or lost retry state');
      truncated = false;
      passed('Ask reserves room for longer replies and rejects a length stop even with valid JSON');
      await click('ws-run');
      assert(!$('ws-error').hidden && $('ws-error').textContent.includes('quotation') && $('ws-answers-panel').hidden, 'Foreign quotation accepted: ' + $('ws-error').textContent);
      await click('ws-run');
      assert($('ws-error').hidden && $('ws-answers').textContent.includes('<script>') && !$('ws-answers').querySelector('script'), 'Missing or unsafe AI draft: ' + $('ws-error').textContent);
      assert(document.activeElement === $('ws-answers-heading'), 'AI draft was not brought into view');
      const citationButton = $('ws-answers').querySelector('button');
      citationButton.focus();
      citationButton.click();
      assert($('ws-citation').open && $('ws-cited-text').querySelector('mark').textContent === '15 April 2024' &&
        $('ws-claim').textContent.includes('<script>') && $('ws-cited-image').src === patient.captures[0].image &&
        $('ws-answers').textContent.includes('1 of 2'), 'Citation did not open matching evidence');
      $('ws-citation').close();
      assert(document.activeElement === citationButton, 'Citation did not return focus');
      stall = true;
      const pendingTask = click('ws-run');
      assert(contextWindow.disabled && replyLimit.disabled, 'Limits changed during a request');
      await click('ws-cancel-ai');
      await pendingTask;
      assert(chatCount === 2 && !$('ws-run').disabled && document.activeElement === $('ws-run'), 'Cancelled task reached the model or blocked retries');
      stall = false;
      await click('ws-run');
      assert(!$('ws-error').hidden && $('ws-error').textContent.includes('changed') && $('ws-run').disabled &&
        $('ws-answers').children.length === 1, 'A model replaced during inference was trusted');
      passed('Mock Ollama blocks cloud mode, sends only selected OCR, rejects unsupported quotes, renders inert text and cancels');
      await click('ws-save');
      const saved = downloads.pop();
      await click('ws-new');
      assert(!$('ws-text').textContent && $('ws-model').disabled && !$('ws-model').value && $('ws-connected').hidden && $('ws-run').disabled, 'New workspace retained old text or consent');
      await $('ws-open').onchange({target:{files:[saved]}});
      assert($('ws-error').hidden && $('ws-answers').children.length === 1 && $('ws-source-list').children.length === 2 && $('ws-model').disabled && !$('ws-model').value && $('ws-connected').hidden && $('ws-run').disabled, 'Restore failed: ' + $('ws-error').textContent);
      assert(!$('ws-answers').textContent.includes('Earlier draft'), 'Reopening changed source identity');
      const bad = JSON.parse(await saved.text());
      bad.captures[0].width++;
      await $('ws-open').onchange({target:{files:[new Blob([JSON.stringify(bad)])]}});
      assert(!$('ws-error').hidden && $('ws-answers').children.length === 1, 'Invalid import replaced open workspace');
      const changedImage = JSON.parse(await saved.text());
      const replacement = document.createElement('canvas');
      replacement.width = changedImage.captures[0].width;
      replacement.height = changedImage.captures[0].height;
      changedImage.captures[0].image = replacement.toDataURL();
      await $('ws-open').onchange({target:{files:[new Blob([JSON.stringify(changedImage)])]}});
      assert($('ws-answers').textContent.includes('Earlier draft'), 'Changed image did not invalidate draft');
      await $('ws-open').onchange({target:{files:[saved]}});
      passed('Workspace retains drafts, images and separate views on reopen, clears consent and preserves existing work on bad import');
      const priorCalls = routes.length;
      await click('ws-select-all');
      await click('ws-ask-selected');
      $('ws-manual').open = true;
      $('ws-task').value = 'question';
      $('ws-task').onchange();
      $('ws-question').value = 'When was closure cancelled?';
      $('ws-question').oninput();
      await click('ws-prepare');
      const prompt = $('ws-prompt').value;
      assert(prompt.includes('When was closure cancelled?'), 'Prompt missing question: ' + $('ws-error').textContent);
      const example = JSON.parse(prompt.split('\n').find(line => line.startsWith('{"requestId"')));
      const claims = [{text:'Cancellation date', citations:[{sourceId:bad.captures[0].id,quote:'15 April 2024'}]}];
      $('ws-reply').value = JSON.stringify({requestId:'wrong',claims,limitations:''});
      await click('ws-import');
      assert(!$('ws-error').hidden && $('ws-answers').children.length === 1 && document.activeElement === $('ws-reply') &&
        $('ws-reply').value.includes('wrong'), 'Wrong prompt accepted or retry state lost');
      $('ws-reply').value = JSON.stringify({...example,claims});
      await click('ws-import');
      assert($('ws-error').hidden && $('ws-answers').children.length === 2 && $('ws-answers').textContent.includes('model unverified') &&
        !$('ws-prompt').value && routes.length === priorCalls, 'Manual reply failure: ' + $('ws-error').textContent);
      passed('Manual local chat verifies the prompt and citations, marks the model unverified and makes no requests');
      const withGap = JSON.parse(await saved.text());
      withGap.gaps.push({at:withGap.created, documentId:'Cath lab note', reason:'Missed a page'});
      withGap.answers[0].claims[0].citations[0].quote = 'The';
      await $('ws-open').onchange({target:{files:[new Blob([JSON.stringify(withGap)])]}});
      await click('ws-ask-step');
      assert($('ws-answers').textContent.includes('Earlier draft') && $('ws-answers').textContent.includes('Current collection gaps: 1'),
        'Draft did not disclose the missed page');
      $('ws-answers').querySelector('button').click();
      assert(!$('ws-next-match').hidden && $('ws-occurrences').textContent.includes('Showing 1'), 'Repeated quote was ambiguous');
      const first = $('ws-cited-text').firstChild.textContent;
      await click('ws-next-match');
      assert($('ws-occurrences').textContent.includes('Showing 2') && $('ws-cited-text').firstChild.textContent.length > first.length,
        'Next occurrence failed to move the highlight');
      $('ws-citation').close();
      await click('ws-new');
      passed('Draft coverage exposes collection gaps independently of the model and repeated quotes can be inspected in context');
    } finally { window.fetch = nativeFetch; }
    const memoPicker = navigator.mediaDevices.getDisplayMedia;
    const memoCanvas = document.createElement('canvas');
    memoCanvas.width = 900;
    memoCanvas.height = 260;
    const ink = memoCanvas.getContext('2d');
    let pageNumber = 1, memoStream;
    const paintMemo = setInterval(() => {
      ink.fillStyle = 'white';
      ink.fillRect(0, 0, 900, 260);
      ink.fillStyle = 'black';
      ink.font = '32px sans-serif';
      ink.fillText('Fictional project report', 35, 70);
      ink.fillText(pageNumber === 1 ? 'The budget is 4200 pounds.' : 'Opening day is 15 July.', 35, 145);
    }, 150);
    navigator.mediaDevices.getDisplayMedia = async () => memoStream = memoCanvas.captureStream(5);
    try {
      await click('ws-share');
      assert(!$('ws-collection').hidden && $('ws-auto').disabled && $('ws-sources').hidden, 'Sharing bypassed preview');
      $('ws-confirm').checked = true;
      $('ws-confirm').onchange();
      await click('ws-auto');
      await until(() => $('ws-text').textContent.includes('4200'), 30000);
      await click('ws-explore-step');
      $('ws-source-list').querySelector('button').click();
      $('ws-image-link').focus();
      await click('ws-image-link');
      const originalView = $('ws-image').src;
      pageNumber++;
      await until(() => $('ws-source-list').children.length === 2, 30000);
      assert($('ws-zoom').open && $('ws-zoom').querySelector('img').src === originalView &&
        $('ws-image').src === originalView && $('ws-text').textContent.includes('4200'), 'Live OCR displaced inspected source');
      $('ws-zoom').close();
      assert(document.activeElement === $('ws-image-link') && !$('ws-latest').hidden, 'Lost focus after zoom or missing latest view');
      await click('ws-latest');
      assert($('ws-text').textContent.includes('15 July'), 'Latest shared source did not open');
      await click('ws-pause');
      await click('ws-stop');
      assert(memoStream.getTracks().every(t => t.readyState === 'ended') && $('ws-source-list').children.length === 2,
        'Workspace missed a view or failed to release the stream');
      await click('ws-new');
      passed('Two changing synthetic shared views require confirmation, run real OCR and release the stream');
    } finally {
      clearInterval(paintMemo);
      memoStream?.getTracks().forEach(track => track.stop());
      navigator.mediaDevices.getDisplayMedia = memoPicker;
    }
    $('app-mode').value = 'audit';
    await $('app-mode').onchange();
    assert(!$('audit-app').hidden && $('workspace-app').hidden, 'Audit example did not open');

    // The same Odin workflow is exercised through the actual browser bridge.
    let workflowCase = C.newCase(dictionary, 'SYN-ODIN-WORKFLOW', '2025-04-29');
    let workflowState = C.workflowNew();
    let workflowResult = C.workflow(workflowCase, workflowState, { action: 'navigate', target: 'review' }, {});
    workflowState = workflowResult.state;
    assert(workflowResult.record === null && workflowResult.view.total === 32 && workflowResult.view.remaining === 32,
      'A workflow query returned case metadata or changed review progress');
    const workflowDecision = { status: 'unknown', value: '', code: '', evidence: [], reviewer: 'SR', note: 'Synthetic incomplete record.' };
    workflowResult = C.workflow(workflowCase, workflowState, { action: 'approval_check', decision: workflowDecision }, {});
    assert(!workflowResult.changed && workflowResult.record === null, 'Preapproval validation approved a field');
    workflowResult = C.workflow(workflowCase, workflowState, { action: 'approve', decision: workflowDecision }, { processing: true });
    assert(workflowResult.error && !workflowResult.changed, 'Pending reads bypassed the Odin approval gate');
    workflowResult = C.workflow(workflowCase, workflowState, { action: 'approve', decision: workflowDecision, advance: true }, {});
    assert(workflowResult.changed && workflowResult.view.unknown === 1 && workflowResult.state.reviewer === 'SR',
      'An explicit Odin action failed to approve exactly one decision and retain same-case initials');
    const otherWorkflowCase = C.newCase(dictionary, 'SYN-OTHER-WORKFLOW', '2025-04-29');
    const isolated = C.workflow(otherWorkflowCase, { ...workflowResult.state, reviewRequested: true, correcting: true }, { action: 'finish_review' }, {});
    assert(!isolated.navigated && !isolated.state.reviewRequested && !isolated.state.correcting && !isolated.state.reviewer,
      'A stale workflow carried reviewer identity or navigation into another case');
    const controls = C.workflowControls({ hasCase: true, session: { mode: 'reading', pending: 0, processing: false, reason: '', viewStatus: '' } });
    assert(controls.controls.find(control => control.id === 'approve-next').disabled &&
      !controls.controls.find(control => control.id === 'go-review').disabled,
    'Odin control state lost the collection-to-review boundary');
    passed('Odin owns review state, bounded query responses, explicit approval and control eligibility; stale case state cannot carry initials or pending navigation');

    // Exercise reopening before OCR so loading/navigation failures are isolated.
    let restoreCase = C.newCase(dictionary, 'SYN-RESTORE', '2025-04-29');
    restoreCase = C.saveDraft(restoreCase, '2.03', {
      status: 'accepted', value: '65.2 kg', code: '', evidence: [], reviewer: 'SR', note: '',
    });
    const restoreFile = new File([C.serializeJSON(restoreCase)], 'restore.json', { type: 'application/json' });
    const readFileText = restoreFile.text.bind(restoreFile);
    let finishLoading;
    const loading = new Promise(resolve => { finishLoading = resolve; });
    restoreFile.text = async () => { await loading; return readFileText(); };
    const reopening = $('restore').onchange({ target: { files: [restoreFile] } });
    try {
      assert($('restore').disabled && $('new-case').disabled, 'Case controls remained enabled during loading');
      assert($('review-panel').hidden && !$('open-panel').hidden, 'Navigation occurred before the file finished loading');
    } finally { finishLoading(); await reopening; }
    assert($('error-summary').hidden, 'Reopening failed: ' + $('error-summary').textContent);
    assert(!$('review-panel').hidden && $('open-panel').hidden, 'Reopening did not enter Review automatically');
    assert(document.activeElement === $('review-heading'), 'Reopening did not focus the Review heading');
    assert(!$('restore').disabled && !$('save-session').disabled, 'Loading did not release the case controls');
    assert($('field-heading').textContent.startsWith('2.03 ') && $('value').value === '65.2 kg', 'Reopening did not select the saved draft');
    assert($('field-state').textContent === 'Unconfirmed edit', 'Reopening promoted the saved draft to a confirmation');
    assert($('step-review').getAttribute('aria-current') === 'step', 'Review navigation was not updated');
    await click('reset');

    const unreadableFile = new File([], 'unreadable.json', { type: 'application/json' });
    unreadableFile.text = async () => { throw Error('Synthetic file read failure'); };
    for (const file of [new File(['{'], 'invalid.json', { type: 'application/json' }), unreadableFile]) {
      await $('restore').onchange({ target: { files: [file] } });
      assert(!$('error-summary').hidden, 'Failed import did not report an error');
      assert(!$('open-panel').hidden && $('review-panel').hidden, 'Failed import navigated to Review');
      assert(!$('restore').disabled && !$('new-case').disabled, 'Failed import left loading controls locked');
      assert(!$('case-info').textContent, 'Failed import installed a case');
    }
    passed('Saved-case reopening waits for loading, selects the draft and enters Review; failed reads/imports unlock controls without navigating');

    await click('quick-demo');
    assert(!$('capture-panel').hidden && !$('pending-image').hidden && !$('same-patient').checked &&
      document.activeElement === $('same-patient') && $('capture-count').textContent === '(0 images)', 'Quick demo did not stop at the screenshot confirmation');
    let quickReads = 0, fictionalOCR = "";
    const trackQuickRead = C.addCapture;
    try {
      C.addCapture = (r, input, ...rest) => {
        quickReads++;
        fictionalOCR = input.text;
        return trackQuickRead(r, input, ...rest);
      };
      await submit('capture-form');
      assert(quickReads === 0 && $('review-panel').hidden, 'Quick demo bypassed confirmation');
      $('same-patient').checked = true;
      await submit('capture-form');
      assert(quickReads === 1 && !$('review-panel').hidden && $('original-preview').open &&
        !$('review-tools').open && $('review-progress').value === 0, 'Quick demo failed to reach a focused provisional Review');
      assert($('notice').textContent.includes('Review is ready') && !/Reading continues|Continue to review/i.test($('notice').textContent),
        'The quick demo still directs reviewers to a hidden capture control');
      assert($('field-heading').textContent.includes('Weight') && $('value').value === '64.2 kg' &&
        $('candidates').textContent.includes('64.2 kg') && !$('enlarge-source').disabled,
        'Quick demo did not present its first sourced measurement: ' + JSON.stringify({
          field: $('field-heading').textContent, proposed: $('value').value, ocr: fictionalOCR,
        }));
      await until(() => $('review-source-image').naturalWidth > 0, 10000);
      assert($('review-source-image').checkVisibility() &&
        $('review-source-name').textContent.includes('2025-04-29'),
        'The original and its document date were not visible beside the proposal');
      await click('enlarge-source');
      assert($('source-dialog').open && $('review-progress').value === 0,
        'Enlarge original did not show the source or changed review progress');
      await click('close-source');
    } finally { C.addCapture = trackQuickRead; }
    await click('reset');
    passed('One-page demo opens a screenshot directly, requires confirmation and reaches provisional evidence with the original available');

    await click('demo-start');
    assert($('timeline').children.length === 3 && $('scope-summary').textContent.includes('2025-05-08'), 'Procedure timeline missing');
    assert(!$('pending-image').hidden && !$('same-patient').checked, 'The full demo did not open its first screenshot');
    for (const index of [4, 1, 2, 3, 5, 6, 7]) {
      if (index !== 4) {
        $('demo-page').selectedIndex = index;
        await $('demo-page').onchange();
      }
      $('same-patient').checked = true;
      await submit('capture-form');
      assert($('error-summary').hidden && !$('capture-panel').hidden, 'Demo OCR did not retain the view: ' + $('error-summary').textContent);
    }
    assert($('coverage').textContent.includes('Letters 1 · Ward notes 2 · Other / unlabelled 4') && $('source-index').textContent.includes('outside review dates'), 'Stream coverage lost');
    await click('go-review');
    assert(!$('review-panel').hidden, 'Demo did not reach review');
    await click('save-session');
    const demo = JSON.parse(await downloads.at(-1).text());
    assert(demo.captures.length === 7 && demo.history.some(e => e.action === 'review_scope'), 'Saved review lost a source or scope');
    assert(demo.fields.every(field => field.status === 'unreviewed'), 'Demo auto-approved a field');
    await click('reset');
    assert($('stay-capture').checked && !$('timeline').children.length && $('demo-picker').hidden, 'Demo leaked into new case');
    passed('Seven embedded pages including letter and ward notes, procedure timeline, coverage and case isolation');
    await newCase();
    await read(['Fictional training record.', 'Weight: 64.2 kg.', 'Weight: 64.2 kg.'], 'Repeated findings');
    openField('Review 2.03 Weight');
    assert($('value').value === '64.2 kg' && document.querySelector('.evidence-checkbox:checked'),
      'Repeated identical findings prevented a source-linked prepared value');
    $('reviewer').value = 'SR';
    const implicit = new KeyboardEvent('keydown', {key:'Enter', bubbles:true, cancelable:true});
    $('reviewer').dispatchEvent(implicit);
    const repeated = new MouseEvent('click', {detail:2, bubbles:true, cancelable:true});
    $('approve-next').dispatchEvent(repeated);
    await submit('review-form');
    assert(implicit.defaultPrevented && repeated.defaultPrevented && $('review-progress').value === 0,
      'Implicit submission or a repeated click bypassed explicit approval');
    await submit('review-form', 'confirm-field');
    assert($('field-state').textContent === 'Confirmed', 'Confirmation failed');
    await click('save-session');
    const serialized = await downloads.at(-1).text(), saved = JSON.parse(serialized);
    assert(saved.captures[0].words.length > 0, 'OCR did not provide coordinates');
    assert(saved.candidates.every(candidate => new Set(candidate.captureIds).size === candidate.captureIds.length), 'Repeated source reference');
    assert(C.caseStats(saved).bytes === encoderLength(C.serializeJSON(saved)), 'Incorrect serialized byte budget');
    const annotated = { ...saved, history: [...saved.history, {
      action: 'synthetic_serialization_check', image: 'lighten-image:1',
      note: 'Fictional — α 😀 "image":"lighten-image:1"', fraction: 0.125,
    }] };
    const annotatedJSON = C.serializeJSON(annotated);
    const annotatedSaved = JSON.parse(annotatedJSON);
    assert(C.caseStats(annotated).bytes === encoderLength(annotatedJSON) &&
      Object.keys(annotated.history.at(-1)).every(key => annotatedSaved.history.at(-1)[key] === annotated.history.at(-1)[key]) &&
      annotatedSaved.captures[0].image === saved.captures[0].image,
      'Image transport changed history, Unicode, numeric encoding or serialized byte accounting');
    await click('reset');
    await $('restore').onchange({ target: { files: [new File([serialized], 'case.json', { type: 'application/json' })] } });
    assert($('error-summary').hidden, $('error-summary').textContent);
    openField('Review 2.03 Weight');
    assert($('field-state').textContent === 'Confirmed', 'Restore lost confirmation');
    passed('Embedded WASM + actual OCR: repeated sentences, coordinates, confirmation and save/reopen');

    // A failed draft write must leave stale export blocked until explicit discard.
    const originalDraftWorkflow = C.workflow;
    await click('change-proposal');
    try {
      C.workflow = (...args) => { if (args[2].action === 'edit') throw Error('Case is too large.'); return originalDraftWorkflow(...args); };
      $('value').value = '65.2 kg'; $('value').dispatchEvent(new Event('input', { bubbles: true }));
      assert($('export-csv').disabled, 'A failed draft enabled stale export');
      await click('discard-edit');
    } finally { C.workflow = originalDraftWorkflow; }
    assert($('value').value === '64.2 kg', 'Discard did not restore the confirmation');
    passed('Failed draft storage blocks export until discarded');

    await newCase('SYN-GUIDED-REVIEW');
    await read(['Fictional training record.', 'Weight: 64.2 kg.', 'Height: 172 cm.'], 'Guided review');
    assert($('field-heading').textContent.startsWith('2.03 '), 'Review did not start with collected evidence');
    assert(!$('field-navigation').open && $('field-position').textContent.includes('awaiting review'), 'Guided review did not focus on the current field');
    assert($('correction-editor').hidden && $('value').value === '64.2 kg' && $('choose-value').checked,
      'A supported single proposal did not prefill the decision with its correction inputs hidden');
    assert(!$('reviewer-entry').hidden && !$('reviewer').value, 'A new case inherited reviewer initials');
    const weightProposal = $('proposal-rows').querySelector('.proposal-option:checked');
    assert(weightProposal?.value === '64.2 kg' && weightProposal.dataset.candidateId &&
      document.querySelector('.evidence-checkbox:checked')?.value === weightProposal.dataset.candidateId,
    'The prepared value lost its exact supporting passage');
    assert(weightProposal.type === 'radio' && weightProposal.labels.length > 0 && weightProposal.getAttribute('aria-describedby'),
      'Proposal selection is missing a native label or evidence description');
    for (const id of weightProposal.getAttribute('aria-describedby').split(/\s+/))
      assert($(id), 'Proposal description points to a missing source element: ' + id);
    for (const id of ['change-proposal', 'next-field'])
      assert($(id).tagName === 'BUTTON' && $(id).type === 'button', id + ' can accidentally submit the approval form');
    const beforeGuidedApproval = C.workflow;
    let guidedApprovals = 0;
    C.workflow = (...args) => { const result = beforeGuidedApproval(...args); if (args[2].action === 'approve' && result.changed && !result.error) guidedApprovals++; return result; };
    try {
      const linkedSource = $('proposal-rows').querySelector('.proposal-source');
      assert(linkedSource && linkedSource.type === 'button' && linkedSource.getAttribute('aria-label'),
        'The proposal has no accessible source-inspection button');
      linkedSource.click();
      assert(guidedApprovals === 0 && /Guided review/.test($('review-source-name').textContent),
        'Inspecting a proposal source approved a field or opened a different document');
      await click('export-csv');
      assert(!(await downloads.at(-1).text()).includes('"accepted","64.2 kg"'), 'Automatic prefill reached export before approval');
      await submit('review-form', 'approve-next');
      assert(guidedApprovals === 0 && document.activeElement === $('reviewer'), 'Missing initials advanced or confirmed the field');
      $('reviewer').value = 'SR'; $('reviewer').dispatchEvent(new Event('input', { bubbles: true }));
      assert($('quick-unknown').hidden, 'Insufficient-information shortcut on supported measurement');
      await click('next-field');
      assert(guidedApprovals === 0 && $('field-heading').textContent.startsWith('2.03b ') && document.activeElement === $('field-heading'),
        'Defer approved a field, ignored the evidence queue or lost keyboard focus');
      assert($('correction-editor').hidden && $('value').value === '172 cm', 'The next supported field did not prepare its own proposal');
      assert($('reviewer-entry').hidden && !$('reviewer-summary').hidden && /SR/.test($('reviewer-summary').textContent),
        'Reviewer initials were not reused visibly within the same case');
      const later = [...$('review-groups').querySelectorAll('select')].find(select => select.parentElement.textContent.startsWith('Deferred'));
      assert(later && later.options.length === 2, 'Deferred work is missing');
      later.value = '2.03'; later.onchange();
      assert($('value').value === '64.2 kg' && $('field-state').textContent === 'Unconfirmed edit', 'Deferring lost the unapproved proposal draft');
      await click('export-csv');
      assert(!(await downloads.at(-1).text()).includes('"accepted","64.2 kg"'), 'A deferred proposal reached export');
      await submit('review-form', 'approve-next');
      assert(guidedApprovals === 1 && $('field-heading').textContent.startsWith('2.03b ') && $('reviewer').value === 'SR',
        'Approve & next failed to confirm once, select evidence next or reuse initials');
      assert(document.activeElement === $('field-heading') && $('review-progress').value === 1, 'Approval did not update focus and progress');
      await click('change-proposal');
      assert(!$('correction-editor').hidden && document.activeElement === $('value'), 'Change did not reveal correction inputs and focus the value');
      $('value').value = '173 cm'; $('value').dispatchEvent(new Event('input', { bubbles: true }));
      assert(guidedApprovals === 1 && $('field-state').textContent === 'Unconfirmed edit', 'Changing a proposal recorded an approval');
      await click('export-csv');
      assert(!(await downloads.at(-1).text()).includes('"accepted","173 cm"'), 'A correction reached export before approval');
      assert($('correction-check').checkVisibility() && $('discrepancy').textContent.includes('172 cm') &&
        $('discrepancy').textContent.includes('173 cm'), 'Correction did not identify the conflicting value');
      await submit('review-form', 'approve-next');
      assert(guidedApprovals === 1 && document.activeElement === $('review-note'), 'Unexplained correction advanced');
      $('review-note').value = 'Synthetic OCR correction';
      $('review-note').dispatchEvent(new Event('input', { bubbles: true }));
      await submit('review-form', 'approve-next');
      assert(guidedApprovals === 1 && document.activeElement === $('source-checked'), 'Unchecked correction advanced');
      await click('check-original');
      assert($('source-dialog').open && /Guided review/.test($('source-heading').textContent), 'Wrong correction source');
      await click('close-source');
      $('source-checked').click();
      const heightSource = document.querySelector('.evidence-checkbox:checked');
      heightSource.checked = false; heightSource.onchange();
      assert(!$('source-checked').checked, 'Evidence change reused an earlier correction check');
      await click('find-evidence');
      assert(document.activeElement === heightSource && !heightSource.checked && $('approve-next').hidden,
        'Choosing a passage must guide the reviewer without checking it for them');
      await submit('review-form', 'approve-next');
      assert(guidedApprovals === 1 && $('field-heading').textContent.startsWith('2.03b ') && !$('error-summary').hidden,
        'A correction without supporting evidence advanced or confirmed');
      heightSource.checked = true; heightSource.onchange();
      $('review-note').value = 'Note on the previous height.';
      $('review-note').dispatchEvent(new Event('input', { bubbles: true }));
      const confirmChange = window.confirm;
      try {
        window.confirm = () => false;
        $('choose-unknown').click();
        assert($('choose-value').checked && $('value').value === '173 cm' && $('review-note').value,
          'Cancelling an outcome change lost the draft or switched the radio');
      } finally { window.confirm = confirmChange; }
      $('choose-unknown').click();
      assert($('value-entry').hidden && !$('value').value && !$('code').value && !$('review-note').value &&
        $('review-note').checkVisibility() && $('review-note').getAttribute('aria-required') === 'true' &&
        $('quick-unknown').hidden && heightSource.checked, 'Switch kept an old reason or lost the evidence');
      await submit('review-form', 'approve-next');
      assert(document.activeElement === $('review-note'), 'Missing reason did not focus the visible input');
      assert(guidedApprovals === 1 && $('field-heading').textContent.startsWith('2.03b '), 'Unknown without a reason advanced or confirmed');
      await click('change-reviewer');
      assert(!$('reviewer-entry').hidden && document.activeElement === $('reviewer'), 'Changing reused initials did not reveal and focus their input');
      $('reviewer').value = 'AB'; $('reviewer').dispatchEvent(new Event('input', { bubbles: true }));
      $('review-note').value = 'Synthetic workflow test: insufficient information for this decision.';
      $('review-note').dispatchEvent(new Event('input', { bubbles: true }));
      await submit('review-form', 'approve-next');
      assert(guidedApprovals === 2 && $('field-heading').textContent.startsWith('2.01 ') && $('review-progress').value === 2,
        'Unknown with a reason failed to advance to the remaining fields');
      await click('save-session');
      let almostDone = JSON.parse(await downloads.at(-1).text());
      assert(document.activeElement === $('worklist'), 'Last evidence decision did not focus remaining work');
      assert($('field-editor').hidden && $('pass-end').checkVisibility(), 'Opened an empty field without an explicit choice');
      await click('pass-finish');
      assert(document.activeElement === $('finish-heading') && $('finish-rows').children.length === 32 &&
        $('finish-open').textContent.includes('30 still open') && $('finish-rows').textContent.includes('64.2 kg') &&
        !$('finish-rows').textContent.includes('173 cm') && $('finish-checks').children.length === 2,
        'Partial summary missing, incorrect or includes a draft');
      await click('finish-review');
      await click('check-unmatched');
      assert(!$('field-editor').hidden && document.activeElement === $('field-heading'), 'Unmatched fields were inaccessible');
      assert(!$('correction-editor').hidden && $('change-proposal').hidden && $('approve-next').hidden &&
        $('confirm-field').hidden && $('reviewer-entry').hidden && !$('decision').querySelector(':checked') &&
        $('value-entry').hidden && $('reason-entry').hidden && !$('next-field').hidden,
        'Empty decision needs unselected choices and Defer without unrelated inputs or approval');
      $('choose-unknown').focus();
      $('choose-unknown').click();
      assert(document.activeElement === $('choose-unknown') && $('decision-feedback').getAttribute('role') === 'status' &&
        $('decision-feedback').textContent.includes($('note-label').textContent), 'Selecting a choice lost focus or failed to announce the next input');
      assert(!$('quick-unknown').hidden && $('unknown-reason').textContent.includes('Diagnosis') &&
        !$('review-note').value && guidedApprovals === 2,
        'Checking Unknown must leave the reason blank and offer a separate suggestion');
      await click('prepare-unknown');
      assert($('choose-unknown').checked && $('review-note').value.includes('Diagnosis') &&
        $('review-progress').value === 2 && guidedApprovals === 2 && $('quick-unknown').hidden,
        'Drafting Unknown approved the field or lost its reason');
      const groups = $('review-groups').querySelectorAll('select');
      const drafts = [...groups].find(select => select.parentElement.textContent.startsWith('Drafts'));
      assert(drafts && drafts.options.length === 2, 'Draft did not appear exactly once');
      await click('discard-edit');
      assert(!$('decision').querySelector(':checked') && $('quick-unknown').hidden && $('approve-next').hidden,
        'Discard failed to restore an unmatched field');
      assert(almostDone.fields.find(field => field.field === '2.03').reviewer === 'SR' &&
        almostDone.fields.find(field => field.field === '2.03b').reviewer === 'AB',
      'Changing reused initials modified a previous approval or failed to identify the current reviewer');
      // Seed a nearly finished fictional case to exercise the final explicit action.
      for (const f of almostDone.fields) if (f.status === 'unreviewed' && f.field !== '2.01')
        almostDone = C.reviewField(almostDone, f.field, {
          status: 'unknown', value: '', code: '', evidence: [], reviewer: 'SR', note: 'Synthetic fixture: information unavailable.',
        });
      const almostDoneFile = new File([C.serializeJSON(almostDone)], 'guided.json', { type: 'application/json' });
      await click('reset');
      await $('restore').onchange({ target: { files: [almostDoneFile] } });
      assert($('error-summary').hidden && $('field-heading').textContent.startsWith('2.01 ') && $('review-progress').value === 31,
        'Reopening did not select the remaining decision');
      assert(!$('correction-editor').hidden && !$('proposal-rows').querySelector('.proposal-option:checked') &&
        !$('decision').querySelector(':checked'), 'An unmatched field was preselected after reopen');
      $('choose-value').click();
      assert($('value').checkVisibility() && !$('review-note').checkVisibility() && $('evidence-help').checkVisibility(),
        'Manual value did not show source instructions or hid the input');
      $('value').value = 'Unsubstantiated test value';
      $('value').dispatchEvent(new Event('input', { bubbles: true }));
      await submit('review-form', 'approve-next');
      assert(document.activeElement === $('manual-source-text') && $('manual-evidence').open &&
        $('approve-next').hidden && guidedApprovals === 2, 'Unsupported manual value advanced or left the source picker hidden');
      $('choose-na').click();
      assert($('review-note').checkVisibility() && $('value-entry').hidden && $('quick-unknown').hidden &&
        !$('review-note').value && !$('value').value && $('approve-next').textContent.includes('Not applicable'),
        'Not applicable needs a reason, no prefill, and a distinct approval label');
      $('reviewer').value = 'SR'; $('reviewer').dispatchEvent(new Event('input', { bubbles: true }));
      await submit('review-form', 'approve-next');
      assert(document.activeElement === $('review-note') && guidedApprovals === 2, 'Blank Not applicable was approved');
      $('review-note').value = 'Synthetic exclusion reason';
      $('review-note').dispatchEvent(new Event('input', { bubbles: true }));
      $('choose-unknown').click();
      assert(!$('review-note').value && guidedApprovals === 2, 'Reason crossed between unrelated outcomes');
      $('reviewer').value = 'SR'; $('review-note').value = 'Synthetic fixture: information unavailable.';
      await submit('review-form', 'approve-next');
      assert(guidedApprovals === 3 && $('review-progress').value === 32 && !$('review-complete').hidden,
        'The final explicit approval did not complete the review');
      assert(document.activeElement === $('review-complete'), 'Completed review did not focus the save guidance');
      await click('change-proposal');
      $('review-note').value = 'Reconsidering this synthetic decision.';
      $('review-note').dispatchEvent(new Event('input', { bubbles: true }));
      assert($('review-progress').value === 31 && $('review-complete').hidden && guidedApprovals === 3,
        'An unfinished edit was counted as approved');
    } finally { C.workflow = beforeGuidedApproval; }
    passed('Empty fields start with no outcome. Changing choices requires fresh reasons and a separate approval.');
    passed('Evidence-linked proposals prefill without approval; Change reveals corrections; Defer preserves drafts; initials stay case-scoped and each approval advances exactly one field');

    // Simulate OCR that differs from the fictional image, then check a complete
    // correction, its audit record, and a saved case with a mismatched decision.
    await click('reset');
    let misread = C.newCase(dictionary, 'SYN-OCR-CORRECTION', '2025-04-29');
    misread = C.addCapture(misread, {
      image: imageURL(['Weight: 64.2 kg.']), width: 1200, height: 720,
      documentId: 'Fictional measurement', documentDate: '2025-04-29', relation: 'procedure',
      text: 'Weight: 84.2 kg.', words: [], confidence: 99, samePatient: true,
    }).record;
    const reopenCorrection = async data => {
      const file = new File([C.serializeJSON(data)], 'correction.json', { type: 'application/json' });
      await $('restore').onchange({ target: { files: [file] } });
      assert($('error-summary').hidden, $('error-summary').textContent);
    };
    await reopenCorrection(misread);
    await until(() => $('review-source-image').naturalWidth > 0, 10000);
    assert($('value').value === '84.2 kg' && $('original-preview').open &&
      $('review-source-image').checkVisibility() &&
      $('review-source-image').getAttribute('src') === misread.captures[0].image &&
      $('review-source-name').textContent.includes('2025-04-29'),
      'A conflicting OCR reading did not show its retained original by default');
    await click('enlarge-source');
    assert($('source-dialog').open && $('source-image').getAttribute('src') === misread.captures[0].image &&
      $('review-progress').value === 0, 'Enlargement did not preserve the original and unapproved decision');
    await click('close-source');
    await click('change-proposal');
    for (const [id, value] of [['value', '64.2 kg'], ['reviewer', 'SR'], ['review-note', 'The image shows 64.2 kg. OCR read 84.2 kg.']]) {
      $(id).value = value;
      $(id).dispatchEvent(new Event('input', { bubbles: true }));
    }
    await click('search-value');
    assert($('search-result').textContent.includes('No exact text match') && !$('source-checked').checked &&
      $('manual-source-text').selectionStart === $('manual-source-text').selectionEnd, 'Unmatched correction reused an earlier selection');
    await click('check-original');
    await click('close-source');
    $('source-checked').click();
    await submit('review-form', 'approve-next');
    await click('go-finish');
    assert($('save-session').checkVisibility() && $('finish-rows').textContent.includes('64.2 kg') &&
      !$('finish-rows').textContent.includes('84.2 kg'), 'Summary does not show the confirmed correction');
    await click('save-session');
    const corrected = JSON.parse(await downloads.at(-1).text());
    assert(corrected.history.at(-1).checkedAgainstOriginal, 'Missing checked correction history');
    await click('reset');
    await reopenCorrection(corrected);
    assert($('review-progress').value === 1, 'Checked correction was lost on reopen');
    await click('reset');
    corrected.fields.find(f => f.field === '2.03').value = '99 kg';
    await reopenCorrection(corrected);
    await click('export-csv');
    assert($('review-progress').value === 0 && !(await downloads.at(-1).text()).includes('99 kg'),
      'Changed measurement reused a different correction on reopen');
    passed('A checked OCR correction survives save and reopen. A changed measurement requires review again.');

    await click('reset');
    const measurement = text => ({
      image: imageURL([text]), width: 1200, height: 720, text, documentId: 'Fictional measurements',
      documentDate: '2025-04-29', relation: 'procedure', words: [], confidence: 99, samePatient: true,
    });
    let conflicting = C.newCase(dictionary, 'SYN-RESELECT', '2025-04-29');
    conflicting = C.addCapture(conflicting, measurement('Weight: 64.2 kg.')).record;
    conflicting = C.saveDraft(conflicting, '2.03', {
      status: 'accepted', value: '64.2 kg', reviewer: 'SR', code: '0007', note: 'Earlier fictional note',
      evidence: [conflicting.candidates.find(c => c.field === '2.03').id],
    });
    conflicting = C.addCapture(conflicting, measurement('Weight: 99 kg.')).record;
    await reopenCorrection(conflicting);
    assert($('approve-next').hidden && !$('proposal-rows').querySelector(':checked') &&
      $('proposal-summary').textContent.includes('64.2 kg') && $('reviewer').value === 'SR',
      'A competing measurement failed to withdraw the selection or erased the draft');
    $('choose-value').click();
    assert(!$('value').value && !$('code').value && !$('review-note').value &&
      !$('withdrawn-entry').hidden && $('earlier-entry').textContent.includes('0007') &&
      !$('proposal-rows').querySelector(':checked'), 'Manual entry copied a withdrawn decision or lost its reference');
    await submit('review-form', 'confirm-field');
    assert($('review-progress').value === 0 && document.activeElement === $('value'), 'A blank correction reused the withdrawn weight');
    chooseProposal('99 kg');
    assert(!$('approve-next').hidden && $('review-progress').value === 0, 'Choosing a proposal skipped review');
    await submit('review-form', 'confirm-field');
    assert($('review-progress').value === 1 && $('value').value === '99 kg', 'Explicit conflict resolution failed');

    await click('reset');
    let size = C.newCase(dictionary, 'SYN-SIZE', '2025-04-29');
    size = C.addCapture(size, measurement('Duct 5 mm.')).record;
    const link = C.attachEvidence(size, '7.01', size.captures[0].id, 'Duct 5 mm.');
    size = C.saveDraft(link.record, '7.01', {
      status: 'accepted', value: 'Duct 5 mm', reviewer: 'SR', code: '', note: '', evidence: [link.candidateId],
    });
    await reopenCorrection(size);
    assert($('source-checked').checkVisibility() && !$('source-checked').checked &&
      $('source-check-label').textContent.includes('structure'), 'A named size skipped its identity check');
    await submit('review-form', 'confirm-field');
    assert($('review-progress').value === 0 && document.activeElement === $('source-checked'), 'Unchecked size was approved');
    await click('check-original');
    await click('close-source');
    $('source-checked').click();
    await submit('review-form', 'confirm-field');
    assert($('review-progress').value === 1, 'A checked size could not be approved');
    await click('change-proposal');
    assert($('size-name').checkVisibility() && $('size-name').value === 'Duct' && $('size-amount').value === '5' &&
      !$('value').checkVisibility(), 'The editor did not separate the structure from its size');
    $('size-name').value = 'long';
    $('size-name').dispatchEvent(new Event('input', { bubbles: true }));
    assert(!$('source-checked').checked, 'A changed label retained a previous image check');
    await submit('review-form', 'confirm-field');
    assert($('review-progress').value === 0 && document.activeElement === $('size-name'), 'A qualifier was accepted as a structure');
    passed('Conflicting drafts require another choice. Named sizes require an original-image check.');

    await click('reset');
    let device = C.newCase(dictionary, 'SYN-NUMBERED-DEVICE', '2025-04-29');
    device = C.addCapture(device, measurement('Valve S3 25 mm.')).record;
    const deviceLink = C.attachEvidence(device, '5.04', device.captures[0].id, 'Valve S3 25 mm.');
    device = C.saveDraft(deviceLink.record, '5.04', {
      status: 'accepted', value: '', reviewer: 'SR', code: '', note: '', evidence: [deviceLink.candidateId],
    });
    await reopenCorrection(device);
    for (const [id, value] of [['size-name', 'Valve S3'], ['size-amount', '25']]) {
      $(id).value = value;
      $(id).dispatchEvent(new Event('input', { bubbles: true }));
    }
    assert($('source-checked').checkVisibility() && !$('discrepancy').textContent, 'Numbered device was misread as multiple measurements');
    $('source-checked').click();
    await submit('review-form', 'confirm-field');
    await click('export-csv');
    assert((await downloads.at(-1).text()).includes('"accepted","Valve S3 25 mm"'), 'Size inputs failed to round-trip through approval and CSV');
    passed('A numbered device and a separate millimetre measurement survive approval and export.');

    // The reviewer has typed a value for a field with no search results.
    await click('reset');
    let missed = C.newCase(dictionary, 'SYN-MISSED-PASSAGE', '2025-04-29');
    const supported = 'Fictional finding ALPHA was documented.';
    for (const text of ['Other observations.', '🫀 Observations.\r\n' + supported + ' Next sentence.']) {
      missed = C.addCapture(missed, {
        image: imageURL(text.split('\n')), width: 1200, height: 720,
        documentId: 'Fictional letter', documentDate: '2025-04-29', relation: 'procedure', text,
        words: [], confidence: 99, samePatient: true,
      }).record;
    }
    const missedFile = new File([C.serializeJSON(missed)], 'missed.json', { type: 'application/json' });
    await $('restore').onchange({ target: { files: [missedFile] } });
    openField('Review 2.01 Diagnosis');
    $('choose-value').click();
    $('value').value = 'Fictional finding ALPHA';
    $('value').dispatchEvent(new Event('input', { bubbles: true }));
    $('reviewer').value = 'SR';
    $('reviewer').dispatchEvent(new Event('input', { bubbles: true }));
    assert($('find-evidence').checkVisibility() && $('approve-next').hidden && $('confirm-field').hidden &&
      $('field-save-hint').textContent.includes('draft'), 'No direct route to evidence for a typed value');
    await click('find-evidence');
    const picker = $('manual-capture'), sourceText = $('manual-source-text');
    assert($('manual-evidence').open && document.activeElement === picker && picker.options.length === 2 &&
      picker.options[0].text !== picker.options[1].text, 'Screenshot picker did not distinguish views');
    assert(picker.selectedIndex === 1 && sourceText.value.slice(sourceText.selectionStart, sourceText.selectionEnd) === 'Fictional finding ALPHA' &&
      $('approve-next').hidden && !document.querySelector('.evidence-checkbox:checked'), 'Literal search linked a match or used incorrect offsets');
    sourceText.select();
    picker.selectedIndex = 0; picker.onchange();
    await click('attach-source');
    assert(!$('error-summary').hidden && document.activeElement === sourceText && $('approve-next').hidden &&
      $('value').value === 'Fictional finding ALPHA', 'Selection leaked across views or failure erased the value');
    picker.selectedIndex = 1; picker.onchange();
    const startOfTerm = sourceText.value.indexOf('ALPHA');
    sourceText.setSelectionRange(startOfTerm, startOfTerm + 5);
    $('attach-source').focus();
    await click('attach-source');
    const linked = document.querySelector('.evidence-checkbox:checked');
    assert(linked && $('quote-' + linked.value).textContent === supported && document.activeElement === $('quote-' + linked.value) &&
      $('value').value === 'Fictional finding ALPHA' && $('reviewer').value === 'SR' && $('error-summary').hidden &&
      $('approve-next').checkVisibility() && $('find-evidence').hidden && $('review-progress').value === 0,
      'Linking a selected passage lost context, changed the typed value or approved it: ' + $('error-summary').textContent);
    await click('save-session');
    const linkedDraft = JSON.parse(await downloads.at(-1).text());
    assert(linkedDraft.drafts[0].evidence.join() === linked.value &&
      linkedDraft.candidates.find(c => c.id === linked.value).captureIds.join() === missed.captures[1].id,
      'Saved draft points to the wrong screenshot');
    await submit('review-form', 'approve-next');
    assert($('review-progress').value === 1, 'Explicit approval failed after manual linking');
    await click('step-finish');
    const jump = [...$('finish-rows').querySelectorAll('button')].find(button => button.textContent.startsWith('2.01 '));
    jump.click();
    assert($('field-heading').textContent.startsWith('2.01 ') && !$('review-panel').hidden, 'Summary could not reopen a field');
    $('manual-evidence').open = true;
    picker.selectedIndex = 0; picker.onchange(); sourceText.select();
    await click('attach-source');
    await click('enlarge-source');
    assert($('source-dialog').open && $('source-position').textContent.includes('view 1 of 2') &&
      document.querySelectorAll('.evidence-checkbox:checked').length === 2 && $('review-progress').value === 0,
      'Newly linked view was not shown or the previous approval was retained');
    await click('close-source');
    passed('A typed value with no search hits stays provisional until a passage is linked from the chosen screenshot and explicitly approved');

    // Controlled transcripts isolate copying/selection from OCR recognition.
    // The browser still decodes each real synthetic PNG before installing it.
    await click('reset');
    let wordingCase = C.newCase(dictionary, 'SYN-SOURCE-WORDING', '2025-04-29');
    const unsafeWording = '🫀 No coronary compression was seen; vessel perforation remains possible.\nFollow-up is planned.';
    const safeWording = '🫀 Coronary compression was documented during catheterisation.';
    const addWordingSource = (text, documentId) => {
      const added = C.addCapture(wordingCase, {
        image: imageURL(text.split('\n')), width: 1200, height: 720,
        documentId, documentDate: '2025-04-29', relation: 'procedure', text,
        words: [], confidence: 99, samePatient: true,
      });
      wordingCase = added.record;
      return wordingCase.captures.at(-1).id;
    };
    const unsafeCapture = addWordingSource(unsafeWording, 'Qualified fictional finding');
    const unsafeAttached = C.attachEvidence(wordingCase, '7.05', unsafeCapture, unsafeWording);
    wordingCase = unsafeAttached.record;
    const unsafeCandidateId = unsafeAttached.candidateId;
    const safeCapture = addWordingSource(safeWording, 'Unqualified fictional finding');
    const safeAttached = C.attachEvidence(wordingCase, '7.05', safeCapture, safeWording);
    wordingCase = safeAttached.record;
    const safeCandidateId = safeAttached.candidateId;
    addWordingSource('Weight: 64.2 kg.\nHeight: 172 cm.\nA 25 mm valve was implanted.\nThe defect size was 18 mm.', 'Fictional measured values');
    const manualFile = new File([C.serializeJSON(wordingCase)], 'manual-review.json', { type: 'application/json' });
    await $('restore').onchange({ target: { files: [manualFile] } });
    openField('Review 7.05 Catheter Complications');
    const support = [...document.querySelectorAll('.evidence-checkbox')].find(box => box.value === safeCandidateId);
    assert(support && !support.checked && $('decision').checkVisibility() && !$('decision').querySelector(':checked') &&
      $('approve-next').hidden && $('proposal-options').hidden, 'A passage alone must not select a clinical value or outcome');
    support.click();
    assert($('approve-next').hidden && $('review-progress').value === 0, 'Keeping evidence selected a decision');
    $('choose-value').click();
    assert($('value').checkVisibility() && $('evidence-help').hidden && !$('value').value, 'Manual entry lost the linked passage');
    $('value').value = safeWording;
    $('value').dispatchEvent(new Event('input', { bubbles: true }));
    $('reviewer').value = 'SR';
    $('reviewer').dispatchEvent(new Event('input', { bubbles: true }));
    await click('save-session');
    const manualDraft = JSON.parse(await downloads.at(-1).text());
    assert(manualDraft.drafts.find(d => d.field === '7.05').evidence.join() === safeCandidateId &&
      manualDraft.fields.find(f => f.field === '7.05').status === 'unreviewed', 'Manual value lost its source or bypassed approval');
    await submit('review-form', 'approve-next');
    await click('save-session');
    const manualDecision = JSON.parse(await downloads.at(-1).text()).fields.find(f => f.field === '7.05');
    assert(manualDecision.status === 'accepted' && manualDecision.value === safeWording &&
      manualDecision.evidence.join() === safeCandidateId && $('review-progress').value === 1,
      'Explicit approval did not retain exactly the chosen passage and manual value');
    await click('reset');
    passed('A passage without a suggested value supports deliberate manual entry and exactly one field approval');

    wordingCase = C.saveDraft(wordingCase, '7.05', {
      status: 'accepted', value: 'Earlier operator draft', code: 'SYN-UNVERIFIED',
      evidence: [unsafeCandidateId], reviewer: 'SR', note: 'Check the source limitations.',
    });
    const wordingFile = new File([C.serializeJSON(wordingCase)], 'source-wording.json', { type: 'application/json' });
    await $('restore').onchange({ target: { files: [wordingFile] } });
    assert($('error-summary').hidden, $('error-summary').textContent);
    openField('Review 7.05 Catheter Complications');
    const beforeWordingApproval = C.workflow;
    let wordingApprovals = 0;
    C.workflow = (...args) => { const result = beforeWordingApproval(...args); if (args[2].action === 'approve' && result.changed && !result.error) wordingApprovals++; return result; };
    try {
      const useFull = sourceWordingButton(unsafeCandidateId);
      assert(useFull.type === 'button' && useFull.getAttribute('aria-label'), 'Full-passage preparation is not an accessible non-submit action');
      await useFull.onclick(event());
      assert(wordingApprovals === 0 && $('value').value === unsafeWording && !$('code').value && $('correction-editor').hidden,
        'Copying full source wording changed qualifiers, retained a code, opened correction inputs or approved a field');
      assert($('review-note').value.includes(C.sourceWordingNote()) && $('review-note').value.includes('Check the source limitations.') &&
        document.querySelector('.evidence-checkbox:checked')?.value === unsafeCandidateId,
      'Free-text preparation lost its label, earlier note or exact candidate link');
      assert(document.activeElement === $('proposal-summary') && /Qualified fictional finding/.test($('review-source-name').textContent),
        'Prepared source wording lost its summary focus or original image link');
      await click('export-csv');
      assert(!(await downloads.at(-1).text()).includes('"accepted","' + unsafeWording.replace(/"/g, '""') + '"'),
        'Copied source wording reached export without approval');
      const unsafeQuote = $('quote-' + unsafeCandidateId);
      const unsafeStart = unsafeQuote.textContent.indexOf('coronary compression');
      selectQuoteRange(unsafeQuote, unsafeStart, unsafeStart + 'coronary compression'.length);
      await sourceWordingButton(unsafeCandidateId, true).onclick(event());
      assert($('value').value === unsafeWording && wordingApprovals === 0 &&
        /full|entire/i.test(unsafeQuote.closest('.candidate').querySelector('.source-wording-feedback').textContent),
      'A short selection dropped negation/uncertainty or failed to explain why the full passage is needed');
      const safeQuote = $('quote-' + safeCandidateId);
      const safeStart = safeQuote.textContent.indexOf('Coronary compression');
      const selectedWording = 'Coronary compression was documented';
      selectQuoteRange(safeQuote, safeStart, safeStart + selectedWording.length);
      await sourceWordingButton(unsafeCandidateId, true).onclick(event());
      assert($('value').value === unsafeWording && wordingApprovals === 0,
        'A selection from a different candidate replaced the current evidence');
      const crossQuote = document.createRange();
      crossQuote.setStart(unsafeQuote.firstChild, 0);
      crossQuote.setEnd(safeQuote.lastChild, safeQuote.lastChild.textContent.length);
      window.getSelection().removeAllRanges(); window.getSelection().addRange(crossQuote);
      await sourceWordingButton(unsafeCandidateId, true).onclick(event());
      assert($('value').value === unsafeWording && wordingApprovals === 0,
        'A selection spanning different candidate passages replaced the current evidence');
      selectQuoteRange(safeQuote, safeStart, safeStart + selectedWording.length);
      const useSelected = sourceWordingButton(safeCandidateId, true);
      assert(useSelected.type === 'button' && useSelected.getAttribute('aria-label') && useSelected.getAttribute('aria-describedby'),
        'Selected-text preparation is not an accessible non-submit action');
      useSelected.onpointerdown({ button: 0 });
      // Button focus can clear a visible selection; its exact range must survive.
      window.getSelection().removeAllRanges();
      await useSelected.onclick({ ...event(), detail: 1 });
      assert($('value').value === selectedWording && !$('code').value && wordingApprovals === 0 &&
        document.querySelector('.evidence-checkbox:checked')?.value === safeCandidateId,
      'A Unicode-offset selection copied the wrong source text, kept a code or recorded approval');
      await click('next-field'); await click('save-session');
      const wordingSaved = JSON.parse(await downloads.at(-1).text());
      const wordingDraft = wordingSaved.drafts.find(draft => draft.field === '7.05');
      assert(wordingDraft.value === selectedWording && wordingDraft.evidence.join() === safeCandidateId &&
        wordingSaved.fields.find(field => field.field === '7.05').status === 'unreviewed',
      'Deferring source wording lost its exact draft provenance or confirmed it');
      for (const [fieldId, candidateId, selection] of [
        ['2.03', safeCandidateId, null], ['7.05', 'missing-source-candidate', null],
        ['7.05', safeCandidateId, { start: 1, end: safeStart + selectedWording.length }],
        ['7.05', safeCandidateId, { end: safeStart + selectedWording.length }],
        ['7.05', safeCandidateId, { start: safeStart, end: safeStart + 0.5 }],
        ['7.05', safeCandidateId, { start: safeStart, end: safeStart + selectedWording.length, text: 'Invented replacement' }],
      ]) {
        let rejected = false;
        try { C.prepareSourceWording(wordingSaved, fieldId, candidateId, selection, 'SR'); } catch { rejected = true; }
        assert(rejected, 'Source wording accepted wrong ownership, a missing candidate, a split surrogate or a malformed range');
      }
      await click('reset');
      await $('restore').onchange({ target: { files: [new File([JSON.stringify(wordingSaved)], 'deferred-wording.json', { type: 'application/json' })] } });
      openField('Review 7.05 Catheter Complications');
      assert($('value').value === selectedWording && $('field-state').textContent === 'Unconfirmed edit' &&
        $('review-note').value.includes(C.sourceWordingNote()), 'Reopening lost or promoted the deferred free-text proposal');
      for (const label of ['Review 2.03 Weight', 'Review 2.03b Height', 'Review 5.04 Device Size', 'Review 7.01 Vessel or Defect Size']) {
        openField(label);
        assert(!document.querySelector('.use-source-wording, .use-selected-wording'),
          'A structured measurement field exposed free-text fallback: ' + label);
      }
    } finally { C.workflow = beforeWordingApproval; window.getSelection().removeAllRanges(); }
    passed('Source wording copies full context or exact safe selections without retyping, coding or approval; qualifiers, Unicode ranges, provenance and deferred drafts survive; structured measurements retain their validation');

    await click('reset');
    const intact = JSON.parse(serialized);
    const headerOnly = 'data:image/png;base64,' + btoa(atob(intact.captures[0].image.split(',')[1]).slice(0, 33));
    const invalidSources = [
      { ...intact, captures: [{ ...intact.captures[0], image: 'data:image/png;base64,AAAA' }] },
      { ...intact, captures: [{ ...intact.captures[0], image: headerOnly }] },
      { ...intact, captures: [{ ...intact.captures[0], width: intact.captures[0].width - 1 }] },
      { ...intact, captures: [...intact.captures, { ...intact.captures[0], id: 'corrupt-later', image: headerOnly }] },
    ];
    for (const invalid of invalidSources) {
      await $('restore').onchange({ target: { files: [new File([JSON.stringify(invalid)], 'broken-source.json', { type: 'application/json' })] } });
      assert(!$('error-summary').hidden, 'Invalid source image did not report an error');
      assert(!$('open-panel').hidden && $('review-panel').hidden && !$('case-info').textContent,
        'A case with an invalid source became available for review/export');
      assert(!$('restore').disabled && !$('new-case').disabled, 'Source validation left controls locked');
    }
    // Hold the first native decode: later sources must wait, and the case must
    // remain unavailable until every source has decoded with matching dimensions.
    const twoSources = { ...intact, captures: [...intact.captures, { ...intact.captures[0], id: 'second-valid-source' }] };
    const originalSourceDecode = Image.prototype.decode;
    let releaseSource, sourceStarted, decodeCount = 0;
    const sourceReady = new Promise(resolve => { sourceStarted = resolve; });
    const sourceGate = new Promise(resolve => { releaseSource = resolve; });
    Image.prototype.decode = async function () {
      if (decodeCount++ === 0) { sourceStarted(); await sourceGate; }
      return originalSourceDecode.call(this);
    };
    try {
      const reopeningSources = $('restore').onchange({ target: { files: [new File([JSON.stringify(twoSources)], 'intact-sources.json', { type: 'application/json' })] } });
      try {
        await sourceReady;
        assert(decodeCount === 1 && !$('case-info').textContent && $('review-panel').hidden,
          'Source decoding was concurrent or installed a partial case');
        assert($('export-csv').disabled && $('restore').disabled, 'Source validation unlocked controls early');
      } finally { releaseSource(); await reopeningSources; }
      assert(decodeCount === 2 && !$('review-panel').hidden && $('error-summary').hidden,
        'An intact case did not recover after failed source imports');
      openField('Review 2.03 Weight');
      assert($('field-state').textContent === 'Confirmed', 'Valid source validation lost the confirmation');
    } finally { Image.prototype.decode = originalSourceDecode; }
    passed('Imported sources decode sequentially before Review; invalid image data, dimensions and later sources reject the entire import');

    progress('Sharing: preparing synthetic streams');
    const savedShare = navigator.mediaDevices.getDisplayMedia;
    const savedPlay = $('screen-video').play;
    const sharingCanvas = document.createElement('canvas'); sharingCanvas.width = 1200; sharingCanvas.height = 720;
    sharingCanvas.getContext('2d').fillRect(0, 0, 1200, 720);
    const sharedStreams = [];
    const sharedStream = () => { const value = sharingCanvas.captureStream(2); sharedStreams.push(value); return value; };
    // A static canvas may not supply a frame to a later captureStream consumer.
    // Draw after attachment as well; keep real video playback in this test.
    let frame = 0;
    const frameTimer = setInterval(() => {
      const context = sharingCanvas.getContext('2d');
      context.fillStyle = frame++ % 2 ? '#000' : '#fff';
      context.fillRect(0, 0, 1, 1);
      for (const value of sharedStreams)
        for (const track of value.getVideoTracks())
          if (track.readyState === 'live') track.requestFrame?.();
    }, 100);
    let finishOldPicker, rejectOldPicker, finishPlay;
    const beginPicker = () => {
      navigator.mediaDevices.getDisplayMedia = () => new Promise((resolve, reject) => {
        finishOldPicker = resolve; rejectOldPicker = reject;
      });
      return click('share-screen');
    };
    try {
      await stage('Sharing: close the imported case and open the first test case', () => newCase('SYN-PICKER-OLD'));
      const closingPicker = beginPicker();
      assert($('share-screen').disabled && !$('stop-sharing').disabled, 'Pending picker cannot be stopped');
      await stage('Sharing: close the case with a pending picker', () => click('reset'));
      await stage('Sharing: open a case before the old picker completes', () => newCase('SYN-PICKER-NEW'));
      const lateStream = sharedStream(); finishOldPicker(lateStream);
      await stage('Sharing: late picker after case closure', () => closingPicker);
      assert(lateStream.getTracks().every(track => track.readyState === 'ended') && !$('screen-video').srcObject,
        'A late picker attached a stream after its case closed');
      assert($('error-summary').hidden && $('case-info').textContent.startsWith('SYN-PICKER-NEW'), 'Late picker affected the new case');

      const stoppedPicker = beginPicker();
      await stage('Sharing: stop a pending picker', () => click('stop-sharing'));
      const stoppedStream = sharedStream(); finishOldPicker(stoppedStream);
      await stage('Sharing: picker cancelled by Stop sharing', () => stoppedPicker);
      assert(stoppedStream.getTracks().every(track => track.readyState === 'ended') && !$('screen-video').srcObject,
        'Stop sharing did not invalidate the pending picker');

      const rejectedPicker = beginPicker();
      await stage('Sharing: stop the picker that will fail later', () => click('stop-sharing'));
      const currentStream = sharedStream();
      navigator.mediaDevices.getDisplayMedia = async () => currentStream;
      await stage('Sharing: current sharing preview', () => click('share-screen'));
      rejectOldPicker(Error('Old synthetic picker denied'));
      await stage('Sharing: obsolete picker rejection', () => rejectedPicker);
      assert($('screen-video').srcObject === currentStream && currentStream.getTracks().every(track => track.readyState === 'live') && $('error-summary').hidden,
        'An obsolete picker failure stopped the newer sharing request');
      const oldTrack = currentStream.getVideoTracks()[0];
      await stage('Sharing: stop the current stream', () => click('stop-sharing'));

      let playStarted;
      const playGate = new Promise(resolve => { finishPlay = resolve; });
      const playReady = new Promise(resolve => { playStarted = resolve; });
      $('screen-video').play = () => { playStarted(); return playGate; };
      const waitingStream = sharedStream(); navigator.mediaDevices.getDisplayMedia = async () => waitingStream;
      const waitingForPlay = click('share-screen');
      await stage('Sharing: controlled video playback starting', () => playReady);
      await stage('Sharing: close the case while playback is pending', () => click('reset'));
      await stage('Sharing: open the replacement playback case', () => newCase('SYN-PLAY-NEW'));
      $('screen-video').play = savedPlay;
      const newerStream = sharedStream(); navigator.mediaDevices.getDisplayMedia = async () => newerStream;
      await stage('Sharing: new sharing preview after case change', () => click('share-screen'));
      finishPlay();
      await stage('Sharing: obsolete video playback completion', () => waitingForPlay);
      oldTrack.dispatchEvent(new Event('ended'));
      assert(waitingStream.getTracks().every(track => track.readyState === 'ended') && $('screen-video').srcObject === newerStream,
        'Obsolete video playback or ended event replaced the current stream');
      assert(newerStream.getTracks().every(track => track.readyState === 'live') && $('error-summary').hidden,
        'Obsolete sharing callbacks stopped the current stream');
    } finally {
      clearInterval(frameTimer);
      finishPlay?.();
      $('screen-video').play = savedPlay;
      $('stop-sharing').onclick();
      for (const value of sharedStreams) for (const track of value.getTracks()) track.stop();
      navigator.mediaDevices.getDisplayMedia = savedShare;
    }
    passed('Sharing requests belong to their case; stop, closure, obsolete failures, playback and ended events preserve the current stream');

    await newCase();
    await read(['Planned procedures:', 'ASD closure.', 'VSD closure.'], 'Fictional plan');
    openField('Review 3.07 Type of Procedure');
    assert(/Planned procedures/i.test($('candidates').textContent), 'OCR heading was lost');
    assert(/Check planned event/.test($('candidates').textContent), 'Planned event was not flagged');
    assert($('field-state').textContent === 'Needs review', 'Suggestion became confirmed');
    passed('Actual OCR preserves section headings and the review boundary');

    await newCase();
    await read(['The investigation found no evidence of'], 'Scrolling fragments');
    await read(['endocarditis. Follow-up is arranged.'], 'Scrolling fragments');
    openField('Review 2.07 Comorbid Conditions');
    assert(/Capture boundary/.test($('candidates').textContent), 'Missing boundary warning');
    await click('enlarge-source'); await click('previous-source');
    assert(/no evidence of/i.test($('source-text').textContent), 'Preceding qualifier is inaccessible');
    await click('next-source');
    assert(/endocarditis/i.test($('source-text').textContent), 'Next view is inaccessible');
    await click('close-source');
    passed('Scrolling excerpts remain separate and adjacent captured views expose qualifiers');

    for (const stage of [0, 1]) {
      await newCase(); await upload(imageURL(['First selected image.']));
      $('crop-w').value = 64; $('crop-h').value = 64;
      const originalDecode = Image.prototype.decode;
      let calls = 0, release, started;
      const pending = new Promise(resolve => { started = resolve; });
      Image.prototype.decode = function () {
        if (calls++ === stage) {
          started();
          return new Promise((resolve, reject) => { release = () => originalDecode.call(this).then(resolve, reject); });
        }
        return originalDecode.call(this);
      };
      try {
        const crop = $('apply-crop').onclick(event()); await pending;
        await upload(imageURL(['Newer selected image.']));
        const replacement = $('pending-image').src;
        await release(); await crop;
        assert($('pending-image').src === replacement, 'An old crop replaced the newer image');
        assert($('error-summary').hidden, $('error-summary').textContent);
        assert(!$('same-patient').checked, 'Replacement kept old case confirmation');
      } finally { Image.prototype.decode = originalDecode; }
    }
    passed('Native image/canvas crop races preserve the newer image at both decoding stages');

    await newCase(); await upload(imageURL([]));
    $('document-id').value = 'Blank fictional image'; $('same-patient').checked = true;
    await submit('capture-form');
    assert(/read enough text/.test($('error-summary').textContent), 'Blank image did not report failed OCR');
    const originalShare = navigator.mediaDevices.getDisplayMedia;
    const canvas = document.createElement('canvas'); canvas.width = 2560; canvas.height = 1600;
    const ctx = canvas.getContext('2d');
    const paintWeight = weight => {
      ctx.fillStyle = 'white'; ctx.fillRect(0, 0, canvas.width, canvas.height);
      ctx.fillStyle = 'black'; ctx.font = '60px sans-serif'; ctx.fillText('Weight: ' + weight + ' kg.', 200, 300);
    };
    paintWeight('64.2');
    let syntheticStream;
    navigator.mediaDevices.getDisplayMedia = async () => syntheticStream = canvas.captureStream(2);
    const mediaTimer = setInterval(() => {
      ctx.fillStyle = 'black'; ctx.fillRect(0, 0, 1, 1);
      syntheticStream?.getVideoTracks().forEach(track => { if (track.readyState === 'live') track.requestFrame?.(); });
    }, 100);
    const originalRecognize = LightenOCR.WorkerPool.prototype.recognize;
    const originalApprove = C.workflow;
    let approvals = 0;
    C.workflow = (...args) => { const result = originalApprove(...args); if (args[2].action === 'approve' && result.changed && !result.error) approvals++; return result; };
    let releaseRead, readStarted, readCalls = 0;
    const readGate = new Promise(resolve => { releaseRead = resolve; });
    const readReady = new Promise(resolve => { readStarted = resolve; });
    LightenOCR.WorkerPool.prototype.recognize = async function (...args) {
      readCalls++; readStarted(); await readGate;
      return originalRecognize.apply(this, args);
    };
    try {
      await stage('Automatic reading: preview the shared window', () => click('share-screen'));
      const fitted = C.captureDimensions(canvas.width, canvas.height);
      assert($('region-crop').width === fitted.width && $('region-crop').height === fitted.height,
        'Shared preview was not automatically fitted to the OCR budget');
      assert(/reduced/.test($('region-quality').textContent), 'A reduced view did not disclose its readability check');
      $('region-confirm').checked = true; $('region-confirm').dispatchEvent(new Event('change'));
      assert($('start-session').disabled, 'Waiting image allowed collection');
      await click('discard-pending');
      assert($('document-id').value === 'Shared document 1' && !$('document-date').value && $('relation').value === 'unknown',
        'Shared document defaults invented clinical metadata or failed to assign a label');
      assert($('start-session').disabled && !$('region-confirm').checked && !$('same-patient').checked,
        'Discard carried consent into automatic reading');
      assert($('error-summary').hidden, 'Discard kept an obsolete error');
      $('region-confirm').checked = true; $('region-confirm').dispatchEvent(new Event('change'));
      assert(!$('start-session').disabled && $('manual-case-check').hidden, 'One view/case confirmation did not enable shared reading');
      await click('start-session');
      await withTimeout(readReady, 'automatic reading begins', 10000);
      await submit('review-form', 'confirm-field');
      assert(approvals === 0 && /Open Review/.test($('error-summary').textContent),
        'Hidden review form: approvals=' + approvals + '; error=' + $('error-summary').textContent);
      const probeX = Math.floor(50 * fitted.width / canvas.width), probeY = Math.floor(50 * fitted.height / canvas.height);
      const probe = () => $('region-crop').getContext('2d').getImageData(probeX, probeY, 1, 1).data;
      ctx.fillStyle = 'red'; ctx.fillRect(30, 30, 60, 60);
      await until(() => probe()[0] > 200 && probe()[1] < 60, 10000);
      assert(!/1 images/.test($('capture-count').textContent), 'Preview waited for OCR instead of following the shared window');
      ctx.fillStyle = 'white'; ctx.fillRect(30, 30, 60, 60);
      await until(() => probe()[0] > 240 && probe()[1] > 240 && probe()[2] > 240, 10000);
      assert($('live-evidence').querySelectorAll('input,select,textarea').length === 0, 'Live findings introduced an approval/input control');
      await click('capture-now'); await click('capture-now'); await click('capture-now');
      assert(/Reading automatically/.test($('reading-status').textContent), 'A full OCR queue interrupted automatic reading');
      assert(!$('go-review').disabled && !$('go-review-bottom').disabled, 'Review was unavailable during automatic OCR');
      await click('go-review-bottom');
      assert($('review-panel').hidden && /Finishing reads/.test($('review-action').textContent) &&
        $('go-review').disabled && $('go-review-bottom').disabled,
        'Review opened or its request controls remained available before accepted work finished');
      releaseRead();
      await until(() => !$('review-panel').hidden, 65000);
      assert(readCalls === 3, 'Review did not drain all three accepted reads');
      assert(/1 images/.test($('capture-count').textContent), 'Review did not retain the completed read');
      LightenOCR.WorkerPool.prototype.recognize = originalRecognize;
      await click('add-more'); await click('change-document');
      assert($('document-id').value === 'Shared document 2' && !$('region-confirm').checked,
        'Changing document reused a source label or its confirmation');
      $('region-options').open = true;
      $('region-x').value = 100; $('region-y').value = 100; $('region-w').value = 1600; $('region-h').value = 900;
      await click('set-region');
      paintWeight('65.2');
      $('region-confirm').checked = true; $('region-confirm').dispatchEvent(new Event('change'));
      await click('start-session');
      await until(() => /2 images/.test($('capture-count').textContent), 65000);
      ctx.fillStyle = 'white'; ctx.fillRect(0, 0, canvas.width, canvas.height);
      await until(() => /No readable text in this view/.test($('ocr-status').textContent), 65000);
      assert(/Reading automatically/.test($('reading-status').textContent) && /2 images/.test($('capture-count').textContent),
        'An empty automatic read interrupted collection or retained an unreadable source');
      assert(!$('collection-gaps').hidden && /No readable text/.test($('gap-list').textContent),
        'An empty automatic view lost its coverage gap');
      await click('go-review'); await until(() => !$('review-panel').hidden, 65000);
      await click('save-session');
      const automatic = JSON.parse(await downloads.at(-1).text());
      assert(automatic.captures.map(c => c.documentId).join('|') === 'Shared document 1|Shared document 2', 'Separate shared documents lost their identity');
      assert(automatic.captures.every(c => c.width * c.height <= 2100000) && automatic.fields.every(f => f.status === 'unreviewed'),
        'Automatic collection exceeded its budget or confirmed a field');
      assert(approvals === 0 && /65\.2/.test($('live-findings').textContent), 'Automatic findings were approved or did not update live');
      passed('Live preview follows scrolling independently of OCR; automatic reading keeps a bounded queue and separates documents');
      openField('Review 2.03 Weight');
      assert(!$('proposal-rows').querySelector('.proposal-option:checked') && $('field-warnings').textContent,
        'Conflicting document values were silently preselected or lost their warnings');
      $('reviewer').value = 'SR'; chooseProposal('65.2 kg');
      assert($('value').value === '65.2 kg' && $('choose-value').checked &&
        $('proposal-rows').querySelector('.proposal-option:checked') && approvals === 0,
        'Selecting a conflicting proposal lost its radio choice or skipped the unapproved draft');
      await click('export-csv');
      assert(approvals === 0 && !(await downloads.at(-1).text()).includes('"accepted","65.2 kg"'), 'A suggestion bypassed explicit approval');
      await submit('review-form', 'confirm-field');
      assert(approvals === 1 && $('field-state').textContent === 'Confirmed',
        'Explicit approval: count=' + approvals + '; state=' + $('field-state').textContent + '; error=' + $('error-summary').textContent);
      await click('export-csv');
      assert((await downloads.at(-1).text()).includes('"accepted","65.2 kg"'), 'Approved value was not available for manual export');
      await click('add-more'); await click('change-document');
      assert($('region-x').value === '100' && $('region-y').value === '100' && $('region-w').value === '1600' && $('region-h').value === '900',
        'Changing documents required selecting the same crop again');
      assert(!$('region-confirm').checked && $('start-session').disabled, 'A new document inherited consent');
      paintWeight('66.2');
      $('region-confirm').checked = true; $('region-confirm').dispatchEvent(new Event('change'));
      await click('start-session');
      await until(() => /3 images/.test($('capture-count').textContent), 65000);
      await click('go-review'); await until(() => !$('review-panel').hidden, 65000);
      openField('Review 2.03 Weight');
      await click('export-csv');
      assert(approvals === 1 && $('field-state').textContent === 'Needs review' && !(await downloads.at(-1).text()).includes('"accepted","65.2 kg"'),
        'New automatic evidence inherited an earlier approval');
      await click('stop-sharing');
    } finally {
      clearInterval(mediaTimer); releaseRead();
      LightenOCR.WorkerPool.prototype.recognize = originalRecognize;
      C.workflow = originalApprove;
      syntheticStream?.getTracks().forEach(track => track.stop());
      $('stop-sharing').onclick();
      navigator.mediaDevices.getDisplayMedia = originalShare;
    }
    passed('Only explicit field approval confirms export values; later automatic evidence requires reapproval');

    await newCase('SYN-REVISIT');
    const revisitCanvas = document.createElement('canvas'); revisitCanvas.width = 1200; revisitCanvas.height = 720;
    const revisitContext = revisitCanvas.getContext('2d');
    const paintRevisit = weight => {
      revisitContext.fillStyle = 'white'; revisitContext.fillRect(0, 0, 1200, 720);
      revisitContext.fillStyle = 'black'; revisitContext.font = '40px sans-serif';
      revisitContext.fillText('Weight: ' + weight + ' kg.', 80, 180);
    };
    paintRevisit('64.2');
    let revisitStream, revisitReads = 0;
    const beforeRevisitShare = navigator.mediaDevices.getDisplayMedia;
    const beforeRevisitRead = LightenOCR.WorkerPool.prototype.recognize;
    navigator.mediaDevices.getDisplayMedia = async () => revisitStream = revisitCanvas.captureStream(5);
    LightenOCR.WorkerPool.prototype.recognize = function (...args) {
      revisitReads++; return beforeRevisitRead.apply(this, args);
    };
    const revisitTimer = setInterval(() => {
      revisitContext.fillStyle = 'black'; revisitContext.fillRect(0, 0, 1, 1);
      revisitStream?.getVideoTracks().forEach(track => { if (track.readyState === 'live') track.requestFrame?.(); });
    }, 100);
    const assertRevisited = async expectedReads => {
      // A negative assertion must span the sampler and settle windows.
      await new Promise(resolve => setTimeout(resolve, 2200));
      assert(/Reading automatically/.test($('reading-status').textContent) && /exact view was already read/.test($('reading-status').textContent),
        'A successfully retained view was not recognised on revisit');
      assert(revisitReads === expectedReads, 'Revisiting an exact view called OCR again');
    };
    try {
      await stage('Revisit: prepare an actual shared canvas stream', () => click('share-screen'));
      $('region-confirm').checked = true; $('region-confirm').dispatchEvent(new Event('change'));
      await click('start-session');
      await until(() => /1 images/.test($('capture-count').textContent) && !$('save-session').disabled, 65000);
      const firstPreview = $('region-crop').toDataURL('image/png');
      paintRevisit('65.2');
      await until(() => /2 images/.test($('capture-count').textContent) && !$('save-session').disabled, 65000);
      const secondPreview = $('region-crop').toDataURL('image/png');
      assert(firstPreview !== secondPreview && revisitReads === 2, 'A changed measurement did not trigger a new read');
      paintRevisit('64.2');
      await until(() => $('region-crop').toDataURL('image/png') === firstPreview, 10000);
      await assertRevisited(2);
      paintRevisit('65.2');
      await until(() => $('region-crop').toDataURL('image/png') === secondPreview, 10000);
      await assertRevisited(2);
      await click('pause-session'); await click('resume-session');
      await until(() => /exact view was already read/.test($('reading-status').textContent), 10000);
      assert(revisitReads === 2, 'Pause/resume forgot successfully retained views');
      revisitContext.fillStyle = 'white'; revisitContext.fillRect(0, 0, 1200, 720);
      await until(() => revisitReads === 3 && /No readable text/.test($('ocr-status').textContent) && !$('save-session').disabled, 65000);
      paintRevisit('64.2');
      await until(() => $('region-crop').toDataURL('image/png') === firstPreview, 10000);
      await assertRevisited(3);
      revisitContext.fillStyle = 'white'; revisitContext.fillRect(0, 0, 1200, 720);
      await until(() => revisitReads === 4 && /No readable text/.test($('ocr-status').textContent) && !$('save-session').disabled, 65000);
      assert(/2 images/.test($('capture-count').textContent), 'An unsuccessful view entered retained history');
      paintRevisit('65.2');
      await until(() => $('region-crop').toDataURL('image/png') === secondPreview, 10000);
      await assertRevisited(4);
      // The optional manual action deliberately bypasses the automatic cache.
      await click('capture-now');
      await until(() => revisitReads === 5 && !$('save-session').disabled, 65000);
      assert(/2 images/.test($('capture-count').textContent), 'Forced reread duplicated an unchanged retained source');
      await click('change-document');
      $('region-confirm').checked = true; $('region-confirm').dispatchEvent(new Event('change'));
      await click('start-session');
      await until(() => /3 images/.test($('capture-count').textContent) && !$('save-session').disabled, 65000);
      assert(revisitReads === 6, 'An identical view in a new document was incorrectly suppressed');
      await click('stop-sharing');
    } finally {
      clearInterval(revisitTimer);
      LightenOCR.WorkerPool.prototype.recognize = beforeRevisitRead;
      navigator.mediaDevices.getDisplayMedia = beforeRevisitShare;
      revisitStream?.getTracks().forEach(track => track.stop());
      $('stop-sharing').onclick();
    }
    passed('Revisited exact views skip OCR across pause/resume; changed pixels, manual rereads and new documents still read');

    assert(document.documentElement.scrollWidth <= innerWidth + 1, 'Horizontal overflow at current viewport');
    passed('No horizontal overflow at the current viewport; inspect other widths and keyboard behavior manually');
    await click('reset');
    const imageForFileCheck = seed => {
      const canvas = document.createElement('canvas'); canvas.width = 512; canvas.height = 256;
      const ctx = canvas.getContext('2d'), pixels = ctx.createImageData(512, 256);
      let state = seed + 1;
      for (let i = 0; i < pixels.data.length; i += 4) {
        state ^= state << 13; state ^= state >>> 17; state ^= state << 5;
        pixels.data[i] = state & 255; pixels.data[i + 1] = state >>> 8 & 255;
        pixels.data[i + 2] = state >>> 16 & 255; pixels.data[i + 3] = 255;
      }
      ctx.putImageData(pixels, 0, 0); ctx.fillStyle = 'white'; ctx.fillRect(0, 0, 512, 60);
      ctx.fillStyle = 'black'; ctx.font = '24px sans-serif'; ctx.fillText('Weight: 64.2 kg.', 15, 40);
      return { image: canvas.toDataURL('image/png'), width: 512, height: 256 };
    };
    report.sourceStorage = await LightenFileTests.run({ C, dictionary, assert, makeImage: imageForFileCheck, progress });
    passed('Local evidence files bound pending image data for 600 views across 15 documents; reopen, source checks, drafts and write failures preserve review');
    const originalPicker = window.showSaveFilePicker, originalFileApproval = C.workflow;
    const approvedFile = new LightenFileTests.TestFileHandle(); let fileApprovals = 0;
    window.showSaveFilePicker = async () => approvedFile;
    C.workflow = (...args) => { const result = originalFileApproval(...args); if (args[2].action === 'approve' && result.changed && !result.error) fileApprovals++; return result; };
    try {
      await newCase('SYN-FILE-UI'); await read(['Weight: 64.2 kg.'], 'Fictional file source');
      await click('add-more'); await click('choose-evidence-file');
      assert(C.sourceStats().fileBacked && C.sourceStats().bufferedBytes === 0, 'Explicit file setup did not migrate sources out of the image buffer');
      await click('go-review'); openField('Review 2.03 Weight');
      assert($('value').value === '64.2 kg' && document.querySelector('.evidence-checkbox:checked'),
        'File-backed review lost the prepared proposal or its supporting passage');
      $('reviewer').value = 'SR';
      const intactBytes = approvedFile.bytes.slice();
      const text = new TextDecoder().decode(approvedFile.bytes);
      const firstImage = text.indexOf('data:image/png;base64,');
      assert(firstImage >= 0, 'UI evidence file has no source image');
      approvedFile.bytes[firstImage + 90] ^= 1;
      await submit('review-form', 'confirm-field');
      assert(fileApprovals === 0 && !$('error-summary').hidden, 'Corrupted file source bypassed the approval check');
      approvedFile.bytes = intactBytes;
      await submit('review-form', 'confirm-field');
      assert(fileApprovals === 1 && $('field-state').textContent === 'Confirmed', 'Explicit approval with intact file evidence failed');
      await click('save-session');
      const saved = await approvedFile.getFile();
      await click('reset'); await $('restore').onchange({ target: { files: [saved] } });
      assert(!$('review-panel').hidden && $('error-summary').hidden,
        'File reopen failed to enter Review: ' + $('error-summary').textContent);
      // Reopening prioritizes unfinished fields; inspect the approved field explicitly.
      openField('Review 2.03 Weight');
      assert($('field-state').textContent === 'Confirmed', 'File reopen lost the approved decision');
      await click('reset');
    } finally {
      window.showSaveFilePicker = originalPicker; C.workflow = originalFileApproval;
    }
    passed('Local file enablement is explicit; corrupt sources block approval; intact sources, approval and checkpoint reopening survive the UI flow');
    progress('CSV export: hold source verification and fail a concurrent edit');
    const exportPicker = window.showSaveFilePicker, exportVerify = C.verifyEvidence, exportWorkflow = C.workflow;
    const exportHandle = new LightenFileTests.TestFileHandle();
    let exportStarted, releaseExport;
    const exportReady = new Promise(resolve => { exportStarted = resolve; });
    const exportGate = new Promise(resolve => { releaseExport = resolve; });
    let exporting;
    try {
      await $('restore').onchange({ target: { files: [new File([serialized], 'export-race.json', { type: 'application/json' })] } });
      assert($('error-summary').hidden, $('error-summary').textContent);
      window.showSaveFilePicker = async () => exportHandle;
      await click('add-more'); await click('choose-evidence-file'); await click('go-review');
      openField('Review 2.03 Weight'); await click('change-proposal');
      C.verifyEvidence = async (...args) => { exportStarted(); await exportGate; return exportVerify(...args); };
      const downloadsBefore = downloads.length;
      exporting = $('export-csv').onclick(event());
      await stage('CSV export: waiting for supporting sources', () => exportReady);
      // A queued Review request must not replace an edit that later fails to save.
      await $('step-review').onclick(event()); // Previously queued navigation intent.
      C.workflow = (...args) => { if (args[2].action === 'edit') throw Error('Synthetic draft capacity failure'); return exportWorkflow(...args); };
      $('value').value = '65.2 kg'; $('value').dispatchEvent(new Event('input', { bubbles: true }));
      assert($('export-csv').disabled, 'Failed concurrent edit left CSV enabled');
      releaseExport(); await exporting;
      assert(downloads.length === downloadsBefore && !$('error-summary').hidden,
        'An old approved CSV downloaded after a concurrent edit failed');
      assert($('value').value === '65.2 kg' && $('export-csv').disabled,
        'Pending Review overwrote the failed edit or unlocked stale export');
      C.workflow = exportWorkflow; C.verifyEvidence = exportVerify;
      await click('discard-edit');
      await click('export-csv');
      assert(downloads.length === downloadsBefore + 1 && (await downloads.at(-1).text()).includes('"accepted","64.2 kg"'),
        'Explicit discard did not restore a fresh, source-checked export');
    } finally {
      releaseExport(); if (exporting) await exporting;
      C.workflow = exportWorkflow; C.verifyEvidence = exportVerify; window.showSaveFilePicker = exportPicker;
      await click('reset');
    }
    passed('CSV export rechecks failed edits after source verification; pending Review preserves the failed input until explicit recovery');

    progress('Case closure: hold cleanup and attempt overlapping closure/opening');
    await newCase('SYN-CLOSE-RACE');
    const originalCloseSource = C.closeSourceFile;
    let cleanupStarted, releaseCleanup, closeCalls = 0, closing;
    const cleanupReady = new Promise(resolve => { cleanupStarted = resolve; });
    const cleanupGate = new Promise(resolve => { releaseCleanup = resolve; });
    C.closeSourceFile = async () => { if (++closeCalls === 1) { cleanupStarted(); await cleanupGate; } return originalCloseSource(); };
    try {
      closing = $('reset').onclick(event());
      await stage('Case closure: waiting for resource cleanup', () => cleanupReady);
      assert($('reset').disabled && $('new-case').disabled && $('restore').disabled,
        'Case controls unlocked before resource cleanup completed');
      await $('reset').onclick(event());
      $('reference').value = 'SYN-EARLY-REPLACEMENT'; await submit('case-form');
      assert(closeCalls === 1 && /SYN-CLOSE-RACE/.test($('case-info').textContent),
        'Overlapping closure or early replacement entered the pending cleanup');
      releaseCleanup(); await closing;
      assert(!$('new-case').disabled && !$('restore').disabled && !$('case-info').textContent,
        'Completed closure did not release controls and clear the case');
      await newCase('SYN-AFTER-CLOSE');
      assert(/SYN-AFTER-CLOSE/.test($('case-info').textContent), 'Cleanup cleared the replacement case');
    } finally {
      releaseCleanup(); if (closing) await closing;
      C.closeSourceFile = originalCloseSource;
      await click('reset');
    }
    passed('Case closure locks replacement and repeated close requests until cleanup finishes; the next case remains intact');

    progress('Interpretation: text request, untrusted results, model drafts and stale evidence');
    let modelCase = C.newCase(dictionary, 'SYN-MODEL-BROWSER', '2025-04-29');
    const modelText = 'History: Pulmonary valve replacement was completed in 2019.\nA repeat intervention is planned for 2027; it has not been performed.';
    modelCase = C.addCapture(modelCase, {
      image: imageURL(modelText.split('\n')), width: 1200, height: 720,
      documentId: 'Fictional intervention history', documentDate: '2025-04-29', relation: 'historical',
      text: modelText, words: [], confidence: 99, samePatient: true,
    }).record;
    await $('restore').onchange({ target: { files: [new File([C.serializeJSON(modelCase)], 'model-case.json', { type: 'application/json' })] } });
    assert($('error-summary').hidden, $('error-summary').textContent);
    $('interpretation-options').open = true;
    assert(!$('interpretation-run').open && $('interpretation-export').disabled && $('interpretation-import').disabled,
      'Model file actions were available before confirming fictional records');
    $('interpretation-synthetic').click();
    assert(!$('interpretation-export').disabled && !$('interpretation-import').disabled, 'Fictional confirmation did not enable the file actions');
    await click('interpretation-export');
    assert($('interpretation-run').open && document.activeElement === $('interpretation-instructions') &&
      lastDownloadName.endsWith('.lighten.request.json') &&
      $('interpretation-command').textContent.includes('--input ' + lastDownloadName + ' --output result.json') &&
      !$('interpretation-command').textContent.includes(modelText), 'Download did not show the next step with the current request filename');
    const modelRequest = JSON.parse(await downloads.at(-1).text());
    assert(modelRequest.schema === 'lighten-interpretation-request/1' && modelRequest.sources[0].text === modelText &&
      !JSON.stringify(modelRequest).includes('data:image') && !JSON.stringify(modelRequest).includes('reviewer'), 'Interpretation request lost text or included images/reviewer data');
    const hashText = async text => [...new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text)))].map(byte => byte.toString(16).padStart(2, '0')).join('');
    const modelResult = {
      schema: 'lighten-interpretation-result/1', requestId: modelRequest.requestId,
      caseId: modelRequest.caseId, dictionaryHash: modelRequest.dictionaryHash, procedureDate: modelRequest.procedureDate,
      model: 'synthetic-browser-model', modelDigest: '0'.repeat(64), serverVersion: 'browser-fixture', createdAt: new Date().toISOString(),
      sourceHashes: await Promise.all(modelRequest.sources.map(async source => ({ captureId: source.captureId, sha256: await hashText(JSON.stringify(source)) }))),
      findings: [{ field: '2.02', resolved_finding: 'Prior pulmonary valve replacement in 2019; repeat intervention remains planned.', code: '',
        decision_rationale: 'Keep completed history separate from a future plan.', updated_running_state: '2019 completed; 2027 planned.', needs_human_review: true,
        evidence: [{ captureId: modelRequest.sources[0].captureId, supporting_snippet: modelText, eventDate: '', dateBasis: 'unknown', temporal_state: 'historical' }] }],
    };
    const importModel = value => $('interpretation-import').onchange({ target: { files: [new File([JSON.stringify(value)], 'model-result.json', { type: 'application/json' })] } });
    await importModel({ ...modelResult, caseId: 'foreign-case' });
    assert(!$('error-summary').hidden && $('interpretation-run').open, 'Foreign-case result was accepted or hid the instructions');
    await importModel(modelResult);
    assert($('error-summary').hidden && !$('interpretation-run').open, 'Valid result did not finish the file exchange');
    const modelFieldName = dictionary.rows.find(row => row.field === '2.02').field_name;
    openField('Review 2.02 ' + modelFieldName);
    const prepareModel = document.querySelector('.use-model-proposal');
    assert(prepareModel && !/\b1 confirmed\b/.test($('progress-text').textContent), 'Import approved a field or failed to present the model proposal');
    await prepareModel.onclick(event());
    assert($('error-summary').hidden && $('value').value === modelResult.findings[0].resolved_finding && !$('code').value &&
      $('review-note').value.includes('Local model interpretation'), 'Model draft lost value, provenance or empty code');
    await click('export-csv');
    assert(!(await downloads.at(-1).text()).includes('"accepted"'), 'Unapproved model draft reached CSV');
    await click('save-session');
    const modelSaved = JSON.parse(await downloads.at(-1).text());
    assert(modelSaved.drafts.length === 1 && modelSaved.history.some(event => event.action === 'model_interpretation'), 'Saving lost model proposals or draft');
    await click('reset');
    await $('restore').onchange({ target: { files: [new File([JSON.stringify(modelSaved)], 'model-saved.json', { type: 'application/json' })] } });
    assert($('error-summary').hidden && $('review-note').value.includes('Local model interpretation'), 'Reopening lost model draft provenance');
    $('reviewer').value = 'SR';
    $('reviewer').dispatchEvent(new Event('input', { bubbles: true }));
    await submit('review-form', 'confirm-field');
    assert($('review-progress').value === 1, 'A current model proposal could not be reviewed');
    assert(!$('interpretation-options').open && !$('interpretation-synthetic').checked && $('interpretation-import').disabled,
      'Reopening retained the earlier confirmation or open model panel');
    $('interpretation-synthetic').click();
    await importModel({ ...modelResult, findings: [] });
    assert($('error-summary').hidden && $('review-progress').value === 0 && $('approve-next').hidden,
      'An abstaining model run left the old approval active');
    await click('export-csv');
    const afterAbstention = await downloads.at(-1).text();
    assert(!afterAbstention.includes('"accepted"'), 'Superseded model approval reached CSV');
    await click('save-session');
    const abstainedCase = JSON.parse(await downloads.at(-1).text());
    await click('reset');
    await reopenCorrection(abstainedCase);
    await click('export-csv');
    assert((await downloads.at(-1).text()) === afterAbstention, 'Reopening changed the model approval status');
    passed('Superseded model findings reopen immediately and export identically before and after saving.');
    await click('reset');
    let staleCase = C.restoreJSON(JSON.stringify(modelSaved));
    staleCase = C.addCapture(staleCase, {
      image: imageURL(['Additional fictional narrative']), width: 1200, height: 720,
      documentId: 'Later fictional view', documentDate: '', relation: 'unknown',
      text: 'Additional fictional narrative.', words: [], confidence: 99, samePatient: true,
    }).record;
    await $('restore').onchange({ target: { files: [new File([C.serializeJSON(staleCase)], 'model-stale.json', { type: 'application/json' })] } });
    assert($('error-summary').hidden && !document.querySelector('.use-model-proposal') && $('candidates').textContent.includes('Stale:'), 'New evidence did not invalidate the model proposal');
    $('interpretation-synthetic').click();
    await importModel(modelResult);
    assert(!$('error-summary').hidden && $('error-summary').textContent.includes('stale'), 'Stale model result was reimported');
    await click('reset');
    passed('Optional model file round trip preserves text/provenance and unapproved drafts; foreign/stale results fail, source hashes interoperate and changed evidence requires reinterpretation');

    result.dataset.status = 'passed'; renderResult('ALL BROWSER CHECKS PASSED');
  } catch (error) {
    // Continue through the common finalizer below.
    result.dataset.status = 'failed'; renderResult(error.message);
    report.functional.error = error.message;
  } finally {
    URL.createObjectURL = createURL; HTMLAnchorElement.prototype.click = anchorClick;
    window.confirm = originalConfirm;
    blobs.clear(); downloads.length = 0;
    report.functional.status = result.dataset.status;
    report.functional.finishedAt = new Date().toISOString();
    publish();
    if (globalThis.LightenAutomatedCheck) {
      console.info('LIGHTEN_BROWSER_REPORT:' + encodeReport(report) + ':END');
    }
  }
  installMeasurements();

  function environment() {
    return {
      userAgent: navigator.userAgent, platform: navigator.platform,
      logicalCpus: navigator.hardwareConcurrency || null,
      deviceMemoryGiBHint: navigator.deviceMemory || null,
      viewport: { width: innerWidth, height: innerHeight, pixelRatio: devicePixelRatio },
      visibility: document.visibilityState,
    };
  }
  function publish() {
    result.dataset.browserReport = encodeReport(report);
  }
  function renderResult(message = '') {
    result.textContent = ['Browser harness revision: ' + harnessRevision, ...findings, ...(message ? [message] : [])].join('\n');
    publish();
  }
  function encodeReport(value) {
    const bytes = new TextEncoder().encode(JSON.stringify(value));
    return btoa(Array.from(bytes, byte => String.fromCharCode(byte)).join(''));
  }
  function warmP95(samples) {
    const ordered = samples.slice(1).map(sample => sample.elapsedMs).sort((a, b) => a - b);
    return ordered.length ? ordered[Math.ceil(ordered.length * 0.95) - 1] : null;
  }
  function installMeasurements() {
    const panel = document.createElement('section');
    const add = (tag, text) => { const node = document.createElement(tag); node.textContent = text; panel.append(node); return node; };
    add('h2', 'Laptop acceptance checks');
    add('p', 'Download the report to record this app’s SHA-256, browser, viewport and results. Add your OS/browser versions, RAM, power mode and memory observations below. Device-memory hints are approximate; total browser/worker memory needs an OS measurement. Use fictional material only.');
    const notesLabel = add('label', 'Machine and run notes ');
    const notes = document.createElement('textarea'); notes.maxLength = 4000; notesLabel.append(notes);
    notes.oninput = () => { report.operatorNotes = notes.value; publish(); };
    for (const [name, label] of [
      ['realSharing', 'Real window picker, scrolling, pause/resume/stop'],
      ['diskRoundTrip', 'Actual JSON/CSV downloads and disk-file reopening'],
      ['offline', 'Disconnected operation and network inspection'],
      ['layout', 'Visual and keyboard checks at 390, 768 and 1366 px'],
      ['memory', 'OS-measured browser/worker memory over 80 captures'],
      ['nativeEvidenceFile', 'Real local evidence-file selection, checkpoint, recovery and reopening'],
      ['longSession', 'One-hour file-backed run across 15 documents and multiple patient cases, with OS memory measurements'],
    ]) {
      const row = add('label', label + ' '), select = document.createElement('select');
      for (const status of ['not_run', 'passed', 'failed', 'blocked']) {
        const option = document.createElement('option'); option.value = status; option.textContent = status; select.append(option);
      }
      select.value = 'not_run'; row.append(select);
      report.manualChecks[name] = { status: 'not_run', source: 'operator' };
      select.onchange = () => { report.manualChecks[name].status = select.value; publish(); };
    }
    add('h3', 'Optional OCR timing and retention run');
    add('p', 'Choose 21–80 distinct fictional narrative screenshots, each PNG/JPEG/WebP under 10 MB and at most 2.1 million pixels. The first read starts a fresh OCR worker; the remaining reads are warm. Timing includes decoding, OCR, evidence updates and Review rendering after the preview is ready. This closes the current synthetic case. Keep this tab visible and leave the app controls alone during the run. Choose 80 images for a retention/memory run; record baseline total browser/worker memory before opening this page, then peak memory throughout the run using the OS.');
    const pickerLabel = add('label', 'Fictional screenshots '), picker = document.createElement('input');
    picker.type = 'file'; picker.multiple = true; picker.accept = 'image/png,image/jpeg,image/webp'; pickerLabel.append(picker);
    const confirmLabel = add('label', ''), synthetic = document.createElement('input'); synthetic.type = 'checkbox';
    confirmLabel.append(synthetic, document.createTextNode('These are representative fictional narrative crops; no real records.'));
    const run = add('button', 'Run OCR timing check'), cancel = add('button', 'Stop after current image');
    run.type = cancel.type = 'button'; cancel.disabled = true;
    run.disabled = report.functional.status !== 'passed';
    const progress = add('pre', 'Timing has not run.'); progress.setAttribute('role', 'status');
    let cancelled = false;
    cancel.onclick = () => { cancelled = true; cancel.disabled = true; progress.textContent = 'Stopping after the current image. Captured evidence will be kept.'; };
    run.onclick = async () => {
      run.disabled = picker.disabled = synthetic.disabled = downloadReport.disabled = true; cancel.disabled = false; cancelled = false;
      const timing = report.timing = { status: 'running', startedAt: new Date().toISOString(), samples: [], environment: environment(), limitsMs: { cold: 15000, warmP95: 8000 } };
      let hidden = document.visibilityState !== 'visible';
      const onVisibility = () => { if (document.visibilityState !== 'visible') hidden = true; };
      document.addEventListener('visibilitychange', onVisibility);
      try {
        assert(synthetic.checked, 'Confirm that every selected image is fictional.');
        const files = [...picker.files];
        assert(files.length >= 21 && files.length <= 80, 'Choose 21–80 different screenshots: one cold read and at least 20 warm reads.');
        timing.expected = files.length; timing.fixtureDeclaration = 'Operator declared representative fictional narrative crops';
        const hashes = new Set(), sources = [];
        for (const file of files) {
          assert(['image/png', 'image/jpeg', 'image/webp'].includes(file.type) && file.size <= 10000000, 'Each image must be PNG/JPEG/WebP and at most 10 MB.');
          const hash = [...new Uint8Array(await crypto.subtle.digest('SHA-256', await file.arrayBuffer()))].map(byte => byte.toString(16).padStart(2, '0')).join('');
          assert(!hashes.has(hash), 'Duplicate image bytes: choose distinct views, not renamed copies.');
          hashes.add(hash); sources.push({ sha256: hash, bytes: file.size });
          if (cancelled) break;
        }
        if (!cancelled) {
          const reference = 'SYN-TIMING-' + Date.now();
          await newCase(reference);
          const ownsCase = () => $('case-info').textContent.startsWith(reference + ' ·');
          assert(ownsCase(), 'Opening the timing case was cancelled.');
          for (let index = 0; index < files.length && !cancelled; index++) {
            assert(!hidden, 'The tab became hidden. Keep it visible and rerun for comparable timings.');
            if (!$('review-panel').hidden) await click('add-more');
            await $('image-file').onchange({ target: { files: [files[index]] } });
            assert($('error-summary').hidden && ownsCase(), 'Image preparation failed or the case changed: ' + $('error-summary').textContent);
            const image = $('pending-image'); await image.decode();
            const width = image.naturalWidth, height = image.naturalHeight;
            assert(width > 0 && height > 0 && width * height <= 2100000, 'Crop each screenshot to at most 2.1 million pixels.');
            $('document-id').value = 'Timing view ' + (index + 1); $('document-date').value = '2025-04-29';
            $('relation').value = 'procedure'; $('same-patient').checked = true;
            $('stay-capture').checked = false; // Measure a single read through Review.
            const started = performance.now(); await submit('capture-form'); const elapsedMs = performance.now() - started;
            assert($('error-summary').hidden && !$('review-panel').hidden && ownsCase(), 'OCR failed or the case changed: ' + $('error-summary').textContent);
            assert($('capture-count').textContent === '(' + (index + 1) + ' images)', 'A screenshot was not retained.');
            assert(!hidden, 'The tab became hidden. Keep it visible and rerun for comparable timings.');
            timing.samples.push({ ...sources[index], ordinal: index + 1, phase: index ? 'warm' : 'cold', elapsedMs, width, height });
            progress.textContent = `${index + 1}/${files.length} images retained; latest ${(elapsedMs / 1000).toFixed(2)} s. Read the OS memory total before closing the case.`;
            publish();
          }
        }
        timing.status = cancelled ? 'cancelled' : 'completed';
        if (cancelled) {
          progress.textContent = `Timing cancelled after ${timing.samples.length} images. No latency gate was evaluated. Captured evidence is kept; the test report is available.`;
        } else {
          timing.coldMs = timing.samples[0].elapsedMs; timing.warmP95Ms = warmP95(timing.samples);
          timing.gates = { cold: timing.coldMs <= 15000, warmP95: timing.warmP95Ms <= 8000 };
          progress.textContent += `\nCold ${(timing.coldMs / 1000).toFixed(2)} s (${timing.gates.cold ? 'passed' : 'failed'}); warm p95 ${(timing.warmP95Ms / 1000).toFixed(2)} s (${timing.gates.warmP95 ? 'passed' : 'failed'}). Download the test report. Evidence remains in the case.`;
        }
      } catch (error) {
        timing.status = 'failed'; timing.error = error.message; progress.textContent = 'Timing run failed: ' + error.message;
      } finally {
        document.removeEventListener('visibilitychange', onVisibility);
        timing.finishedAt = new Date().toISOString(); publish();
        run.disabled = picker.disabled = synthetic.disabled = downloadReport.disabled = false; cancel.disabled = true;
      }
    };
    result.after(panel); publish();
  }
  function encoderLength(text) { return new TextEncoder().encode(text).length; }
  async function withTimeout(operation, stage, timeout = 10000) {
    let timer;
    try {
      return await Promise.race([operation, new Promise((_, reject) => {
        timer = setTimeout(() => reject(Error('Timed out: ' + stage)), timeout);
      })]);
    } finally { clearTimeout(timer); }
  }
  async function until(predicate, timeout) {
    const end = performance.now() + timeout;
    while (!predicate()) {
      if (performance.now() > end) throw Error('Timed out waiting for the browser state');
      await new Promise(resolve => setTimeout(resolve, 50));
    }
  }
})();
