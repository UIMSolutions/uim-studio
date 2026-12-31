'use strict';
// Compilers, debugger, analysis and languages need the local server. It sends HTML fragments for htmx.
if ('server' in document.documentElement.dataset) {
  const tool = id('tool'), content = id('tool-content'), message = id('tool-message');
  const settingsFile = 'uim-studio.json';
  let active = '', marked = null, session = '';
  id('server-tools').hidden = false;

  function show(name, values = {}) {
    flush();
    endSession();
    active = name;
    document.dispatchEvent(new Event('toolopen'));
    tool.hidden = false;
    message.replaceChildren();
    for (const b of document.querySelectorAll('[data-tool]')) b.classList.toggle('on', b.dataset.tool === name);
    cm.refresh();
    return htmx.ajax('POST', '/ui/' + name, {target: content, swap: 'innerHTML', values});
  }
  function command(name) {
    return fetch('/ui/debug/' + name, {method: 'POST', body: new URLSearchParams({session}),
      headers: {'X-UIM-Studio': '1'}});
  }
  function endSession() {
    if (session) command('stop').catch(() => {});
    session = '';
    mark(null);
  }
  function close() {
    endSession();
    active = '';
    tool.hidden = true;
    content.replaceChildren();
    for (const b of document.querySelectorAll('[data-tool]')) b.classList.remove('on');
    cm.refresh();
  }
  for (const b of document.querySelectorAll('[data-tool]'))
    b.onclick = () => active !== b.dataset.tool ? show(b.dataset.tool) : tool.hidden ? tool.hidden = false : close();
  id('tool-close').onclick = close;
  // A hidden tool keeps its content, also a running debugger
  new MutationObserver(() => {
    for (const b of document.querySelectorAll('[data-tool]')) b.classList.toggle('on', !tool.hidden && b.dataset.tool === active);
    if (!tool.hidden) document.dispatchEvent(new Event('toolopen'));
  }).observe(tool, {attributes: true, attributeFilter: ['hidden']});
  document.addEventListener('projectchange', () => { endSession(); if (active) show(active); });

  // Settings of the project, stored as one of its files
  function readSettings() {
    try {
      const value = JSON.parse(p.files[settingsFile] ?? '{}');
      return value && typeof value === 'object' && !Array.isArray(value) ? value : {};
    } catch { return {}; }
  }
  function changeSettings(changes) {
    setFile(settingsFile, JSON.stringify({...readSettings(), ...changes}, null, 4) + '\n');
  }

  // Languages
  async function loadLanguages() {
    try {
      const response = await fetch('/api/v1/languages', {headers: {'X-UIM-Studio': '1'}});
      if (!response.ok) return;
      const result = {};
      for (const item of await response.json())
        for (const extension of item.extensions)
          result[extension] = {id: item.id, name: item.name, mode: item.editorMode, template: item.fileTemplate};
      const previous = languages;
      languages = result;
      for (const path of docs.keys()) {
        const mode = language(path).mode;
        if (path === p.active) cm.setOption('mode', mode || null);
        // Opened again with the new mode when needed
        else if ((previous[path.split('.').pop()]?.mode ?? '') !== mode) docs.delete(path);
      }
      id('lang').textContent = lang(p.active);
      renderTree();
      document.dispatchEvent(new Event('fileopen'));
    } catch { /* The built-in languages remain */ }
  }
  document.body.addEventListener('languagesChanged', loadLanguages);
  loadLanguages();

  // Snippets
  let snippets = [];
  async function loadSnippets() {
    try {
      const response = await fetch('/api/v1/snippets', {headers: {'X-UIM-Studio': '1'}});
      if (response.ok) snippets = await response.json();
    } catch { /* The previous snippets remain */ }
  }
  document.body.addEventListener('snippetsChanged', loadSnippets);
  loadSnippets();
  const insertSnippet = enableSnippets(cm, word => {
    const found = snippets.filter(item => item.prefix === word);
    const current = language(p.active).id;
    return (found.find(item => item.language && item.language === current) ?? found.find(item => !item.language))?.text;
  });
  function takeSelection(field) {
    const from = cm.getCursor('from'), before = cm.getLine(from.line).slice(0, from.ch);
    // The first line may be selected without its indentation
    const lines = ((before.trim() ? '' : before) + cm.getSelection()).split('\n');
    const indent = Math.min(...lines.filter(line => line.trim()).map(line => line.match(/^\s*/)[0].length));
    field.value = lines.map(line => line.slice(Number.isFinite(indent) ? indent : 0)).join('\n');
    field.focus();
  }

  // Templates
  async function post(url, value) {
    const response = await fetch(url, {method: 'POST', body: JSON.stringify(value),
      headers: {'X-UIM-Studio': '1', 'Content-Type': 'application/json'}});
    const result = await response.json();
    if (!response.ok) throw Error(result.error);
    return result;
  }
  chooseTemplate = selected => {
    const list = document.createElement('select'), status = document.createElement('p');
    list.className = 'form-select';
    list.setAttribute('aria-label', 'Vorlage');
    status.setAttribute('role', 'status');
    list.append(new Option('Konsolenprogramm', 'console'));
    body.append(list, status);
    fetch('/api/v1/templates', {headers: {'X-UIM-Studio': '1'}}).then(async response => {
      if (!response.ok) throw Error();
      const value = selected ?? list.value;
      list.replaceChildren(...(await response.json()).map(item => new Option(item.name, item.id)));
      list.value = value;
    }).catch(() => { status.textContent = 'Vorlagen konnten nicht geladen werden.'; });
    return {async create(name) {
      try {
        const result = await post('/api/v1/templates/' + encodeURIComponent(list.value) + '/projects', {name});
        addProject(name, result.files);
      } catch (error) { status.textContent = error.message || 'Projekt konnte nicht angelegt werden.'; }
    }};
  };

  // Package description
  async function convertRecipe(format) {
    const source = recipe(), name = db.name;
    if (!confirm('Kommentare und Formatierung von ' + source + ' gehen verloren. Umwandeln?')) return;
    flush();
    const before = p.files[source];
    try {
      const result = await post('/api/v1/recipes', {name, files: p.files, format});
      if (db.name !== name || p.files[source] !== before) throw Error('Das Projekt wurde inzwischen geändert. Bitte erneut versuchen.');
      replaceFile(source, result.file, result.content);
      if (active === 'build') show('build');
    } catch (error) {
      fail(error);
    }
  }
  function fail(error) {
    const alert = document.createElement('div');
    alert.className = 'alert alert-danger';
    alert.setAttribute('role', 'alert');
    alert.textContent = error.message;
    message.replaceChildren(alert);
    message.scrollIntoView({block: 'nearest'});
  }

  // Breakpoints belong to lines, so they move when the text changes
  const gutter = 'breakpoints';
  cm.on('gutterClick', (_, line, clicked) => {
    if (clicked === 'CodeMirror-foldgutter') return;
    const markers = cm.lineInfo(line).gutterMarkers;
    let dot = null;
    if (!markers?.[gutter]) {
      dot = document.createElement('span');
      dot.className = 'breakpoint';
      dot.textContent = '●';
      dot.title = 'Haltepunkt';
    }
    cm.setGutterMarker(line, gutter, dot);
  });
  function breakpoints() {
    const result = [];
    for (const [path, doc] of docs) doc.eachLine(line => {
      if (line.gutterMarkers?.[gutter]) result.push(path + ':' + (doc.getLineNumber(line) + 1));
    });
    return result.join('\n');
  }
  function mark(link) {
    if (marked) marked.doc.removeLineClass(marked.line, 'background', 'debug-line');
    marked = null;
    if (!link || !Object.hasOwn(p.files, link.dataset.file)) return;
    const line = Number(link.dataset.line) - 1;
    openFile(link.dataset.file, line);
    marked = {doc: cm.getDoc(), line: cm.addLineClass(line, 'background', 'debug-line')};
  }

  // Watched values belong to the project, but not to its files
  function watch(paths) {
    p.watches = paths;
    save();
    return htmx.ajax('POST', '/ui/debug/watch', {target: id('build-result'), swap: 'innerHTML', values: {session}});
  }
  tool.addEventListener('submit', event => {
    if (event.target.id !== 'watch-form') return;
    event.preventDefault();
    const path = event.target.elements.path.value.trim();
    if (!path) return;
    // The server refuses invalid paths, which must not remain in the list
    const previous = p.watches ?? [], project = p;
    if (previous.includes(path)) { event.target.reset(); return; }
    watch([...previous, path]).then(() => {
      if (!message.firstChild) return;
      project.watches = previous;
      save();
    });
  });
  // Every step replaces the view, but what the user has opened stays open
  const opened = new Map();
  tool.addEventListener('toggle', event => {
    if (event.target.dataset.path) opened.set(event.target.dataset.path, event.target.open);
  }, true);

  // Results of the last benchmark for each task, by compiler
  const medians = new Map();
  let task = '';

  // Requests
  document.body.addEventListener('htmx:configRequest', event => {
    const {path, headers, parameters} = event.detail;
    headers['X-UIM-Studio'] = '1';
    if (/^\/ui\/debug\//.test(path)) parameters.watches = (p.watches ?? []).join('\n');
    if (/^\/ui\/debug\/(?!start)/.test(path)) return;
    flush();
    if (path.startsWith('/ui/sharing')) parameters.shared = p.remote?.kind === 'project' ? p.remote.id : '';
    // These views are not about the files
    if (/^\/ui\/(sharing|administration|profile)/.test(path)) return;
    parameters.project = db.name;
    parameters.files = JSON.stringify(p.files);
    if (path === '/ui/build') parameters.compiler = readSettings().compiler ?? '';
    if (path === '/ui/performance/benchmark') {
      // Only results of the same task can be compared
      task = JSON.stringify([db.name, parameters.mode, parameters.arguments, parameters.input]);
      parameters.previous = JSON.stringify(medians.get(task) ?? {});
    }
    if (path === '/ui/debug/start') parameters.breakpoints = breakpoints();
  });
  document.body.addEventListener('htmx:beforeSwap', event => {
    const {xhr} = event.detail;
    if (xhr.status === 401 && document.documentElement.dataset.user) { location.href = '/login'; return; }
    if (xhr.status < 400) {
      message.replaceChildren();
      // A saved form replaces the whole view, but its errors must not
      if (event.detail.target === message) event.detail.target = content;
      return;
    }
    event.detail.shouldSwap = xhr.getResponseHeader('Content-Type')?.startsWith('text/html');
    event.detail.isError = false;
    event.detail.target = message;
  });
  document.body.addEventListener('htmx:sendError', () => {
    message.innerHTML = '<div class="alert alert-danger" role="alert">Lokaler Server nicht erreichbar.</div>';
  });
  /// Errors in red and warnings in yellow, also in the text of the tools.
  function colorOutput(element) {
    const lines = element.textContent.split('\n');
    if (lines.length > 5000) return;
    element.replaceChildren(...lines.flatMap((text, index) => {
      const severity = /\b(error|fatal|fehler)\b[^:]{0,40}:|^\S*(Error|Exception)@|^(Error|Fehler)\b|\bterminated by signal\b/i.test(text) ? 'error'
        : /\b(warning|deprecation|warnung)\b[^:]{0,40}:/i.test(text) ? 'warning' : '';
      const part = document.createElement('span');
      part.className = severity && severity + '-text';
      part.textContent = text + (index < lines.length - 1 ? '\n' : '');
      return [part];
    }));
  }
  document.body.addEventListener('htmx:afterSwap', event => {
    const result = event.detail.target;
    if (result.id === 'build-result' || result.id === 'performance-result')
      for (const output of result.querySelectorAll('pre.tool-output')) colorOutput(output);
    if (result.id === 'build-result')
      setDiagnostics([...result.querySelectorAll('[data-severity]')].map(row => {
        const {file, line} = row.querySelector('[data-file]').dataset;
        return {severity: row.dataset.severity, text: row.lastElementChild.textContent, file, line: Number(line)};
      }));
    if (event.detail.target.id === 'performance-result') event.detail.target.scrollIntoView({block: 'start'});
    if (message.firstChild) message.scrollIntoView({block: 'nearest'});
    const benchmark = id('benchmark-result');
    if (benchmark && !benchmark.dataset.known) {
      benchmark.dataset.known = 'true';
      const values = [...benchmark.querySelectorAll('[data-median]')].map(e => [e.dataset.compiler, Number(e.dataset.median)]);
      medians.set(task, {...medians.get(task), ...Object.fromEntries(values)});
    }
    const state = id('debug-state');
    for (const item of state?.querySelectorAll('details') ?? [])
      if (opened.has(item.dataset.path)) item.open = opened.get(item.dataset.path);
    session = state && state.dataset.status !== 'finished' ? state.querySelector('[name=session]').value : '';
    mark(state?.querySelector('[data-current=true]'));
  });

  // htmx takes over new forms with a short delay. Until then, the browser would put passwords into the address.
  tool.addEventListener('submit', event => event.preventDefault());

  // Links to the code and actions of the views
  tool.addEventListener('click', event => {
    const target = event.target.closest('[data-publish],[data-unpublish],[data-logout],[data-watch],[data-unwatch],[data-file],[data-comment],[data-document],[data-insert],[data-selection],[data-template],[data-recipe]');
    if (!target) return;
    event.preventDefault();
    const {file, line, comment, document: action, insert, selection, template: chosen, recipe: format} = target.dataset;
    const {publish, unpublish, logout} = target.dataset;
    if (publish || unpublish || logout) {
      const action = publish ? remotes.publish() : unpublish ? remotes.unpublish() : remotes.logout();
      action.then(() => { if (active === 'sharing') show('sharing'); }).catch(fail);
    } else if (target.dataset.watch) {
      watch([...new Set([...p.watches ?? [], target.dataset.watch])]);
    } else if (target.dataset.unwatch) {
      watch((p.watches ?? []).filter(path => path !== target.dataset.unwatch));
    } else if (insert) {
      const snippet = snippets.find(item => item.id === insert);
      if (snippet) insertSnippet(snippet.text);
    } else if (selection) {
      takeSelection(id(selection));
    } else if (chosen) {
      showProjects(chosen);
    } else if (format) {
      convertRecipe(format);
    } else if (file) {
      if (Object.hasOwn(p.files, file)) openFile(file, Math.max(0, Number(line) - 1));
      if (innerWidth <= 850) tool.hidden = true;
    } else if (comment) {
      insertComment(comment, Number(line) - 1);
    } else if (action === 'save') {
      setFile('docs/API.md', id('documentation-markdown').value);
      openFile('docs/API.md');
    } else {
      const a = document.createElement('a');
      a.download = db.name + '.md';
      a.href = URL.createObjectURL(new Blob([id('documentation-markdown').value], {type: 'text/markdown'}));
      a.click();
      setTimeout(() => URL.revokeObjectURL(a.href), 30000);
    }
  });
  function insertComment(file, line) {
    openFile(file, line);
    const indent = cm.getLine(line).match(/^\s*/)[0];
    cm.replaceRange(indent + '/// \n', {line, ch: 0});
    cm.setCursor(line, indent.length + 4);
    cm.focus();
    show('documentation');
  }
  tool.addEventListener('change', event => {
    const {language: name} = event.target.dataset;
    if (name) {
      const chosen = [...content.querySelectorAll('[data-language]')].filter(e => e.checked).map(e => e.dataset.language);
      if (!chosen.length) { event.target.checked = true; return; }
      changeSettings({languages: chosen});
    } else if (event.target.id === 'compiler') {
      changeSettings({compiler: event.target.value});
    }
  });

  cm.addKeyMap({'Ctrl-Space': () => show('snippets'), 'Shift-F12': () => {
    const {anchor, head} = cm.findWordAt(cm.getCursor());
    const word = cm.getRange(anchor, head).trim();
    if (/^\w+$/.test(word)) show('analysis', {text: word, locals: 'true'});
  }, 'F5': () => {
    if (active === 'build' && tool.hidden) { tool.hidden = false; return; }
    const run = active === 'build' && content.querySelector('[hx-post="/ui/build/run"]');
    if (run) run.click(); else show('build');
  }});
}
