'use strict';
// Panel to find and replace text in the open file or in the whole project.
const finder = (() => {
  const view = id('finder'), list = id('finder-results'), status = id('finder-status');
  const find = id('find-text'), replace = id('replace-text'), sort = id('finder-sort');
  const maxMatches = 20000, maxShown = 1000;
  const state = {scope: 'project', isRegex: false, isCase: false, isWord: false, isInverted: false, isReversed: false, types: new Set()};
  let found = [], total = 0, isComplete = true, current = null, closed = new Set(), overlay = null, last = null, waiting = 0;

  // Files from GitHub can also be changed without the right to write there
  const canWrite = () => !cm.getOption('readOnly');
  /// Like the editor, which only knows line feeds.
  const textOf = path => (path === p.active ? cm.getValue() : p.files[path]).replace(/\r\n?/g, '\n');
  const inScope = () => state.scope === 'file' ? [p.active] : Object.keys(p.files);

  // Search
  function run() {
    clearTimeout(waiting);
    if (view.hidden) return;
    if (overlay) cm.removeOverlay(overlay);
    overlay = null;
    showTypes();
    found = []; total = 0; isComplete = true;
    find.setCustomValidity('');
    let pattern = null;
    if (find.value) {
      try { pattern = searchPattern(find.value, state); } catch {
        find.setCustomValidity('Ungültiger regulärer Ausdruck');
      }
    }
    if (pattern) {
      for (const path of inScope()) {
        if (state.scope === 'project' && state.types.size && !state.types.has(fileType(path))) continue;
        const text = textOf(path);
        if (state.isInverted) {
          if (!findMatches(text, pattern, {limit: 1}).length) found.push(describe(path, []));
          continue;
        }
        const matches = findMatches(text, pattern, {replacement: replace.value, isRegex: state.isRegex, limit: maxMatches - total});
        if (!matches.length) continue;
        total += matches.length;
        found.push(describe(path, matches));
        if (total >= maxMatches) { isComplete = false; break; }
      }
      if (!state.isInverted) highlight(pattern);
    }
    render();
  }
  const describe = (path, matches) => ({path, matches, size: new Blob([p.files[path]]).size, time: p.times?.[path] ?? 0});
  const later = () => { clearTimeout(waiting); waiting = setTimeout(run, 150); };
  function highlight(pattern) {
    const sticky = new RegExp(pattern.source, pattern.flags);
    overlay = {token(stream) {
      sticky.lastIndex = stream.pos;
      const match = sticky.exec(stream.string);
      if (match?.[0] && match.index === stream.pos) { stream.pos += match[0].length; return 'found'; }
      if (match?.[0]) stream.pos = match.index; else stream.skipToEnd();
      return null;
    }};
    cm.addOverlay(overlay);
  }

  // Results
  const number = (count, one, many) => count.toLocaleString('de-DE') + ' ' + (count === 1 ? one : many);
  function sizeText(size) {
    return size < 1024 ? size + ' B' : (size / 1024).toLocaleString('de-DE', {maximumFractionDigits: 1}) + ' KiB';
  }
  function ageText(time) {
    if (!time) return 'Alter unbekannt';
    const minutes = Math.max(0, Math.floor((Date.now() - time) / 60000));
    if (minutes < 1) return 'gerade eben';
    if (minutes < 60) return 'vor ' + minutes + ' Min.';
    if (minutes < 1440) return 'vor ' + Math.floor(minutes / 60) + ' Std.';
    const days = Math.floor(minutes / 1440);
    return days < 60 ? 'vor ' + number(days, 'Tag', 'Tagen') : new Date(time).toLocaleDateString('de-DE');
  }
  const sorted = () => sortFiles(found, sort.value, state.isReversed);
  /// All matches in the order of the list.
  const flat = () => sorted().flatMap(file => file.matches.map(match => ({path: file.path, match})));
  const isCurrent = (path, match) => current?.path === path && current.from === match.from;

  function element(name, className, text) {
    const result = document.createElement(name);
    result.className = className;
    if (text !== undefined) result.textContent = text;
    return result;
  }
  function render() {
    const position = view.scrollTop, isReplacing = !id('replace-row').hidden && !state.isInverted, mayWrite = canWrite();
    list.replaceChildren();
    let shown = 0;
    for (const file of sorted()) {
      if (shown >= maxShown) break;
      if (state.isInverted) shown++;
      const group = element('div', 'found-file'), head = element('div', 'found-head');
      const directory = file.path.split('/').slice(0, -1).join('/');
      const toggle = button(head, (state.isInverted ? '' : icon(closed.has(file.path) ? 'chevron-right' : 'chevron-down')) + badge(file.path), () => {
        if (state.isInverted) { show(file.path); return; }
        closed.has(file.path) ? closed.delete(file.path) : closed.add(file.path);
        render();
      });
      if (!state.isInverted) toggle.setAttribute('aria-expanded', !closed.has(file.path));
      else if (file.path === p.active) head.classList.add('on');
      toggle.title = file.path;
      const name = element('span', 'found-name', base(file.path));
      if (directory) name.append(element('span', 'found-directory', directory));
      const age = element('span', '', ageText(file.time));
      if (file.time) age.title = 'Geändert am ' + new Date(file.time).toLocaleString('de-DE');
      const details = element('span', 'found-details');
      details.append((state.isInverted ? '' : number(file.matches.length, 'Treffer', 'Treffer') + ' · ') + sizeText(file.size) + ' · ', age);
      toggle.append(name, details);
      if (isReplacing && mayWrite) {
        const all = button(head, icon('replace-all'), () => apply([{path: file.path, matches: file.matches}]));
        all.title = 'Alle in dieser Datei ersetzen';
        all.setAttribute('aria-label', all.title);
      }
      group.append(head);
      for (const match of closed.has(file.path) ? [] : file.matches) {
        if (shown++ >= maxShown) break;
        const row = element('div', 'found-match' + (isCurrent(file.path, match) ? ' on' : ''));
        const go = button(row, '', () => select(file.path, match));
        // Long lines are cut, so that the match is visible
        const cut = match.column > 40 ? match.column - 30 : 0, end = Math.min(match.text.length, match.column + match.to - match.from);
        const before = cut ? '…' + match.text.slice(cut, match.column) : match.text.slice(0, match.column).trimStart();
        go.append(element('span', 'found-line', match.line + 1), before);
        go.append(element(isReplacing && replace.value ? 'del' : 'mark', '', match.text.slice(match.column, end)));
        if (isReplacing && replace.value) go.append(element('ins', '', match.replacement));
        go.append(match.text.slice(end, end + 160));
        if (isReplacing && mayWrite) {
          const one = button(row, icon('replace'), () => apply([{path: file.path, matches: [match]}]));
          one.title = 'Diesen Treffer ersetzen';
          one.setAttribute('aria-label', one.title);
        }
        group.append(row);
      }
      list.append(group);
    }
    const isInvalid = find.validity.customError;
    status.className = isInvalid ? 'error-text' : '';
    status.textContent = isInvalid ? find.validationMessage : !find.value ? '' : state.isInverted ? (found.length ? number(found.length, 'Datei', 'Dateien') + ' ohne diesen Text' : 'Alle durchsuchten Dateien enthalten den Text') : !total ? 'Keine Treffer'
      : (isComplete ? '' : 'Mehr als ') + number(total, 'Treffer', 'Treffer') + ' in ' + number(found.length, 'Datei', 'Dateien')
        + (total > maxShown ? ', angezeigt werden die ersten ' + maxShown.toLocaleString('de-DE') : '');
    id('replace-all').disabled = !total || !mayWrite || !isComplete;
    id('replace-all').title = !mayWrite ? 'Dieses Projekt ist nur lesbar' : isComplete ? '' : 'Zu viele Treffer, bitte die Suche eingrenzen';
    id('replace-undo').hidden = last?.project !== p;
    lucide.createIcons();
    view.scrollTop = position;
  }
  function showTypes() {
    const counts = new Map();
    for (const path of Object.keys(p.files)) counts.set(fileType(path), (counts.get(fileType(path)) ?? 0) + 1);
    for (const type of state.types) if (!counts.has(type)) state.types.delete(type);
    id('finder-types').hidden = state.scope === 'file';
    id('finder-order').hidden = state.scope === 'file';
    id('finder-types').replaceChildren('Dateityp', ...[...counts].sort().map(([type, count]) => {
      const chip = element('button', state.types.has(type) ? 'on' : '', (type ? '.' + type : 'ohne Endung') + ' ' + count);
      chip.type = 'button';
      chip.setAttribute('aria-pressed', state.types.has(type));
      chip.onclick = () => { state.types.has(type) ? state.types.delete(type) : state.types.add(type); run(); };
      return chip;
    }));
  }

  // Navigation
  /// Open a file that has no match.
  function show(path, keepsFocus = false) {
    compare?.close();
    openFile(path);
    render();
    if (keepsFocus) find.focus(); else if (innerWidth <= 850) close();
  }
  function select(path, match, keepsFocus = false) {
    compare?.close();
    if (path !== p.active) openFile(path);
    if (id('editor').hidden) $('#markdown [data-view=split]').click();
    current = {path, from: match.from};
    cm.setSelection(cm.posFromIndex(match.from), cm.posFromIndex(match.to));
    cm.scrollIntoView(null, 120);
    render();
    if (keepsFocus) find.focus(); else if (innerWidth <= 850) close(); else cm.focus();
    list.querySelector('.on')?.scrollIntoView({block: 'nearest'});
  }
  /// Go to the next or previous match, starting at the cursor.
  function step(direction, keepsFocus) {
    run();
    if (state.isInverted) {
      const paths = sorted().map(file => file.path), index = paths.indexOf(p.active);
      if (paths.length) show(paths[index === -1 ? direction > 0 ? 0 : paths.length - 1 : (index + direction + paths.length) % paths.length], keepsFocus);
      return;
    }
    const all = flat();
    if (!all.length) return;
    let index = all.findIndex(({path, match}) => isCurrent(path, match));
    if (index !== -1) index += direction;
    else {
      const cursor = cm.indexFromPos(cm.getCursor('from'));
      index = direction > 0 ? all.findIndex(({path, match}) => path === p.active && match.from >= cursor)
        : all.findLastIndex(({path, match}) => path === p.active && match.from < cursor);
      if (index === -1) index = direction > 0 ? 0 : all.length - 1;
    }
    const {path, match} = all[(index + all.length) % all.length];
    closed.delete(path);
    select(path, match, keepsFocus);
  }

  // Replacing
  /// Change files through their documents, so that breakpoints stay and Ctrl+Z works in each file.
  function apply(files) {
    if (!canWrite()) return;
    flush();
    const before = new Map();
    let count = 0;
    cm.operation(() => {
      for (const {path, matches} of files) {
        const doc = documentOf(path);
        before.set(path, {content: p.files[path]});
        // One step for Ctrl+Z, separate from earlier ones
        doc.changeGeneration(true);
        for (const match of [...matches].reverse())
          doc.replaceRange(match.replacement, doc.posFromIndex(match.from), doc.posFromIndex(match.to), '*replace');
        count += matches.length;
        store(path, doc.getValue());
        before.get(path).result = p.files[path];
      }
    });
    last = {project: p, before};
    current = null;
    finish();
    status.textContent = number(count, 'Treffer', 'Treffer') + ' in ' + number(files.length, 'Datei', 'Dateien') + ' ersetzt. ' + status.textContent;
  }
  function store(path, text) { touch(path); p.files[path] = text; }
  function finish() { flush(); save(); outline(); validate(); run(); }
  function replaceAll() {
    run();
    if (!total || !isComplete || !canWrite()) return;
    if (found.length > 1 && !confirm(number(total, 'Treffer', 'Treffer') + ' in ' + number(found.length, 'Datei', 'Dateien')
      + (replace.value ? ' durch „' + replace.value + '“ ersetzen?' : ' löschen?'))) return;
    apply(found);
  }
  function undo() {
    if (last?.project !== p) return;
    flush();
    const {before} = last, changed = [];
    for (const [path, {content, result}] of before) {
      // Later changes must not get lost
      if (p.files[path] !== result) { changed.push(path); continue; }
      const doc = documentOf(path);
      doc.setValue(content);
      store(path, content);
    }
    last = null;
    finish();
    status.textContent = 'Ersetzen rückgängig gemacht.' + (changed.length ? ' Inzwischen geändert und daher nicht zurückgesetzt: ' + changed.join(', ') : '');
  }

  // Panel
  /// Params: isReplacing = whether to show the field for the replacement, or nothing to keep it as it is
  function open(scope = state.scope, isReplacing = !id('replace-row').hidden) {
    if (dialog.open) dialog.close();
    // The tool keeps its content, for example a debugger
    id('tool').hidden = true;
    state.scope = scope;
    // Only makes sense for many files
    if (scope === 'file' || isReplacing) setOption('isInverted', false);
    view.hidden = false;
    id('search').classList.add('on');
    showReplace(isReplacing);
    for (const b of view.querySelectorAll('[data-scope]')) {
      b.classList.toggle('on', b.dataset.scope === scope);
      b.setAttribute('aria-pressed', b.dataset.scope === scope);
    }
    const selected = cm.getSelection();
    if (selected && !selected.includes('\n') && !view.contains(document.activeElement)) find.value = selected;
    cm.refresh();
    current = null;
    run();
    find.focus();
    find.select();
  }
  function close() {
    if (view.hidden) return;
    view.hidden = true;
    id('search').classList.remove('on');
    if (overlay) cm.removeOverlay(overlay);
    overlay = null;
    cm.refresh();
  }
  function setOption(name, value) {
    const b = view.querySelector('[data-option=' + name + ']');
    state[name] = value;
    b.classList.toggle('on', value);
    b.setAttribute('aria-pressed', value);
  }
  function showReplace(isShown) {
    id('replace-row').hidden = !isShown;
    id('replace-toggle').setAttribute('aria-expanded', isShown);
    id('replace-toggle').classList.toggle('on', isShown);
  }
  id('search').onclick = () => view.hidden ? open(state.scope) : close();
  id('finder-close').onclick = () => { close(); cm.focus(); };
  id('replace-toggle').onclick = () => {
    showReplace(id('replace-row').hidden);
    if (!id('replace-row').hidden) setOption('isInverted', false);
    run();
  };
  id('replace-all').onclick = replaceAll;
  id('replace-undo').onclick = undo;
  id('find-next').onclick = () => step(1);
  id('find-previous').onclick = () => step(-1);
  sort.onchange = render;
  id('finder-reverse').onclick = event => {
    state.isReversed = !state.isReversed;
    event.currentTarget.classList.toggle('on', state.isReversed);
    event.currentTarget.setAttribute('aria-pressed', state.isReversed);
    render();
  };
  for (const b of view.querySelectorAll('[data-scope]')) b.onclick = () => open(b.dataset.scope);
  for (const b of view.querySelectorAll('[data-option]')) b.onclick = () => {
    setOption(b.dataset.option, !state[b.dataset.option]);
    if (state.isInverted && b.dataset.option === 'isInverted') { showReplace(false); open('project'); } else run();
  };
  find.oninput = replace.oninput = () => { current = null; later(); };
  find.onkeydown = event => {
    if (event.key !== 'Enter' || event.isComposing) return;
    event.preventDefault();
    step(event.shiftKey ? -1 : 1, true);
  };
  view.addEventListener('keydown', event => { if (event.key === 'Escape') { close(); cm.focus(); } });
  document.addEventListener('keydown', event => {
    if (dialog.open || event.altKey) return;
    const key = event.key.toLowerCase(), isCommand = event.ctrlKey || event.metaKey;
    if (isCommand && key === 'f') open(event.shiftKey ? 'project' : 'file', false);
    // Cmd+H hides the window on a Mac
    else if (event.ctrlKey && key === 'h') open(event.shiftKey ? 'project' : 'file', true);
    else if (event.key === 'F3' && !view.hidden) step(event.shiftKey ? -1 : 1, view.contains(document.activeElement));
    else return;
    event.preventDefault();
    event.stopPropagation();
  }, true);
  cm.on('change', () => { if (!view.hidden) later(); });
  document.addEventListener('fileopen', () => { if (!view.hidden && state.scope === 'file') later(); });
  document.addEventListener('projectchange', () => { state.types.clear(); closed.clear(); current = null; last = null; run(); });
  document.addEventListener('toolopen', close);
  return {open, close};
})();
