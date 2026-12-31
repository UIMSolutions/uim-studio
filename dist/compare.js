'use strict';
// Two files next to each other with their differences. Files of the open project can be changed here.
compare = (() => {
  const section = $('section'), view = id('compare'), content = id('compare-view'), status = id('compare-status');
  const selects = {left: id('compare-left'), right: id('compare-right')};
  const phrases = {'Toggle locked scrolling': 'Gemeinsames Scrollen ein- oder ausschalten', 'Push to left': 'Nach rechts übernehmen', 'Revert chunk': 'Nach rechts übernehmen',
    'Identical text collapsed. Click to expand.': 'Gleicher Text, ein Klick zeigt ihn'};
  const options = {ignoreWhitespace: false, collapseIdentical: false};
  // Sides: project and path. The project is null for the open one.
  let sides = {left: null, right: null}, merge = null, linked = [], shown = null, current = -1;

  const isOpen = () => !view.hidden;
  const filesOf = side => side.project === null ? p.files : db.projects[side.project]?.files;
  const exists = side => !side || Object.hasOwn(filesOf(side) ?? {}, side.path);
  const isWritable = side => side.project === null && !cm.getOption('readOnly');
  const chunks = () => merge?.leftChunks() ?? [];

  // Files
  function documentFor(side) {
    if (side.project !== null) return new CodeMirror.Doc(filesOf(side)[side.path], language(side.path).mode || null);
    // The copy passes every change on to the document of the file, also for Ctrl+Z
    const source = documentOf(side.path), copy = source.linkedDoc({sharedHist: true});
    linked.push({path: side.path, source, copy});
    return copy;
  }
  function changed(side) {
    // The editor takes care of its own file
    if (syncing || !isWritable(side) || side.path === p.active) return;
    const text = documentOf(side.path).getValue();
    if (p.files[side.path] === text) return;
    touch(side.path);
    p.files[side.path] = text;
    flushLater();
  }
  function dispose() {
    content.replaceChildren();
    for (const {source, copy} of linked) source.unlinkDoc(copy);
    linked = [];
    merge = null;
    current = -1;
  }

  // View
  function build() {
    const scroll = merge?.edit.getScrollInfo();
    dispose();
    showSelects();
    if (sides.left && sides.right) {
      const {left, right} = sides, canLeft = isWritable(left), canRight = isWritable(right);
      content.classList.toggle('only-left', canLeft && !canRight);
      merge = CodeMirror.MergeView(content, {
        ...options, collapseIdentical: options.collapseIdentical ? 3 : false,
        origLeft: documentFor(left), value: documentFor(right), readOnly: !canRight, allowEditingOriginals: canLeft, revertButtons: canLeft || canRight,
        connect: 'align', theme: 'studio', lineNumbers: true, indentUnit: 4, tabSize: 4, matchBrackets: true, autoCloseBrackets: true, phrases,
        extraKeys: {Tab: editor => editor.somethingSelected() ? editor.indentSelection('add') : editor.replaceSelection('    '), 'Ctrl-S': saveAll, 'Cmd-S': saveAll}
      });
      merge.edit.getInputField().setAttribute('aria-label', right.path);
      merge.left.orig.getInputField().setAttribute('aria-label', left.path);
      merge.edit.on('change', () => { changed(right); later(); });
      merge.left.orig.on('change', () => { changed(left); later(); });
      if (merge.left.copyButtons) {
        // The module names this button in English only
        const rename = () => {
          for (const b of merge?.left.copyButtons.querySelectorAll('.CodeMirror-merge-copy-reverse') ?? []) {
            b.title = 'Nach links übernehmen';
            b.setAttribute('aria-label', b.title);
          }
        };
        new MutationObserver(rename).observe(merge.left.copyButtons, {childList: true});
        rename();
      }
      if (scroll) merge.edit.scrollTo(scroll.left, scroll.top);
    }
    showStatus();
  }
  function showSelects() {
    const others = Object.entries(db.projects).filter(([name, item]) => name !== db.name && !item.remote);
    for (const [name, select] of Object.entries(selects)) {
      const side = sides[name], valueOf = (project, path) => JSON.stringify([project, path]);
      const group = (label, project, files) => {
        const element = document.createElement('optgroup');
        element.label = label;
        for (const path of Object.keys(files).sort()) element.append(new Option((project === null ? '' : project + ' › ') + path, valueOf(project, path)));
        return element;
      };
      const empty = new Option('Datei wählen …', '');
      empty.disabled = true;
      select.replaceChildren(empty, group(db.name, null, p.files), ...others.map(([project, item]) => group(project + ' (nur lesen)', project, item.files)));
      select.value = side ? valueOf(side.project, side.path) : '';
      select.title = side ? (side.project ?? db.name) + ' › ' + side.path : '';
    }
  }
  let waiting = 0;
  function later() { clearTimeout(waiting); waiting = setTimeout(showStatus, 300); }
  function showStatus() {
    clearTimeout(waiting);
    if (!isOpen()) return;
    const count = chunks().length;
    if (current >= count) current = -1;
    id('compare-previous').disabled = id('compare-next').disabled = !count;
    id('compare-swap').disabled = !merge;
    if (!merge) status.textContent = 'Zwei Dateien wählen';
    else if (count) status.textContent = (current === -1 ? '' : current + 1 + ' von ') + (count === 1 ? '1 Unterschied' : count + (current === -1 ? ' Unterschiede' : ' Unterschieden'));
    else {
      const [a, b] = [sides.left, sides.right].map(side => filesOf(side)[side.path]);
      status.textContent = a === b ? 'Die Dateien sind gleich' : merge.edit.getValue() === merge.left.orig.getValue() ? 'Nur die Zeilenenden sind verschieden' : 'Nur Leerzeichen sind verschieden';
    }
  }
  /// Go to another difference, after the last one follows the first.
  function step(direction) {
    const list = chunks();
    if (!list.length) return;
    const {line} = merge.edit.getCursor();
    if (current !== -1) current += direction;
    else if (direction > 0) current = Math.max(0, list.findIndex(chunk => chunk.editTo > line));
    else current = list.findLastIndex(chunk => chunk.editFrom < line);
    current = (current + list.length) % list.length;
    const {editFrom} = list[current];
    merge.edit.setCursor(Math.min(editFrom, merge.edit.lastLine()), 0);
    merge.edit.scrollIntoView(null, 120);
    merge.edit.focus();
    showStatus();
  }

  // Actions
  /// Params: left, right = paths in the open project, or nothing to choose them here
  function open(left, right) {
    flush();
    if (!left) {
      // The panes that are open anyway
      const list = p.panes ?? [], slot = Math.min(p.pane ?? 0, list.length - 2);
      if (list.length > 1 && list[slot].path !== list[slot + 1].path) { left = list[slot].path; right = list[slot + 1].path; }
      else left = p.active;
    }
    const side = path => path ? {project: null, path} : null;
    sides = {left: side(left), right: side(right)};
    shown = {project: p, active: p.active};
    view.hidden = false;
    section.classList.add('comparing');
    build();
    if (merge) merge.edit.focus(); else selects.right.focus();
  }
  function close() {
    if (!isOpen()) return;
    flush();
    dispose();
    view.hidden = true;
    section.classList.remove('comparing');
    shown = null;
    panes.refresh();
    cm.focus();
  }
  for (const [name, select] of Object.entries(selects)) select.onchange = () => {
    const [project, path] = JSON.parse(select.value), other = name === 'left' ? 'right' : 'left', previous = sides[name];
    flush();
    sides[name] = {project, path};
    // A file is not compared with itself
    if (sides[other]?.project === project && sides[other].path === path) sides[other] = previous;
    merge?.edit.scrollTo(0, 0);
    build();
    select.focus();
  };
  for (const [name, option] of [['compare-whitespace', 'ignoreWhitespace'], ['compare-collapse', 'collapseIdentical']]) id(name).onclick = () => {
    options[option] = !options[option];
    id(name).classList.toggle('on', options[option]);
    id(name).setAttribute('aria-pressed', options[option]);
    build();
  };
  id('compare-swap').onclick = () => { sides = {left: sides.right, right: sides.left}; build(); };
  id('compare-previous').onclick = () => step(-1);
  id('compare-next').onclick = () => step(1);
  id('compare-close').onclick = close;
  id('compare-open').onclick = () => open();
  view.addEventListener('keydown', event => {
    if (event.key === 'Escape') close();
    else if (event.altKey && ['ArrowUp', 'ArrowDown'].includes(event.key)) step(event.key === 'ArrowUp' ? -1 : 1);
    else return;
    event.preventDefault();
    event.stopPropagation();
  }, true);
  // Whoever chooses a file or a place in it wants to see the editor
  for (const name of ['tree', 'tabs', 'symbols', 'log']) id(name).addEventListener('click', event => {
    const target = event.target.closest('button');
    if (target && !event.target.closest('.close') && (name !== 'tree' || target.dataset.path)) close();
  }, true);
  document.addEventListener('fileopen', () => {
    if (!isOpen()) return;
    if (p !== shown.project || p.active !== shown.active || !exists(sides.left) || !exists(sides.right)) close();
    // The files were read again
    else if (linked.some(({path, source}) => docs.get(path) !== source)) build();
    else showSelects();
  });
  return {open, close, isOpen};
})();
