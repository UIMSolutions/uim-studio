'use strict';
// Several files side by side. There is one editor to write with, which takes the place of the active pane.
// The other panes only show their file, a click on them moves the editor there.
panes = (() => {
  const work = id('work'), main = id('main-pane'), maxPanes = 4, minWidth = 120;
  // One for each pane that is not active: element, cm, source = document of the file, linked = copy of it
  const views = [];
  let handles = [];

  // State. It belongs to the project: panes = path and size of each pane, pane = index of the active one
  function limitActive() {
    if ((p.panes?.length ?? 0) < 2) { delete p.panes; delete p.pane; }
  }
  /// Decide where a file is shown, and free its document. The editor opens the file right after this.
  function prepare(path) {
    if (Array.isArray(p.panes)) {
      if (!p.panes[p.pane]) p.pane = 0;
      if (p.panes[p.pane]?.path !== path) {
        const other = p.panes.findIndex(pane => pane.path === path);
        if (other !== -1) p.pane = other; else if (p.panes.length) p.panes[p.pane].path = path;
      }
      const active = p.panes[p.pane];
      p.panes = p.panes.filter(pane => pane === active || Object.hasOwn(p.files, pane.path) && p.tabs.includes(pane.path));
      p.pane = p.panes.indexOf(active);
      limitActive();
    }
    for (const view of views) if (view.source === docs.get(path) && !view.linked) release(view);
  }

  // Panes that are not active
  function createView() {
    const element = document.createElement('div'), content = document.createElement('div');
    element.className = 'pane';
    content.className = 'pane-body';
    element.append(document.createElement('div'), content);
    element.firstChild.className = 'pane-head';
    work.append(element);
    const options = Object.fromEntries(['theme', 'lineNumbers', 'foldGutter', 'foldOptions', 'gutters', 'indentUnit', 'tabSize'].map(name => [name, cm.getOption(name)]));
    const view = {element, slot: 0, source: null, linked: null, cm: CodeMirror(content, {...options, readOnly: 'nocursor'})};
    content.addEventListener('mousedown', event => press(view, event), true);
    observer.observe(content);
    views.push(view);
  }
  function release(view) {
    if (!view.source) return;
    view.cm.swapDoc(new CodeMirror.Doc(''));
    if (view.linked) view.source.unlinkDoc(view.linked);
    view.source = view.linked = null;
  }
  function removeView() {
    const view = views.pop();
    release(view);
    observer.unobserve(view.element.lastChild);
    view.element.remove();
  }
  /// Show the state of the project.
  function sync() {
    const list = p.panes ?? [{path: p.active, size: 1}], active = p.panes ? p.pane : 0;
    while (views.length > list.length - 1) removeView();
    while (views.length < list.length - 1) createView();
    // A document can only be in one editor. A file that is shown twice needs a linked copy.
    const used = new Set([p.active]), wanted = [];
    list.forEach((pane, slot) => {
      if (slot === active) return;
      const view = views[wanted.length], source = documentOf(pane.path), isCopy = used.has(pane.path);
      used.add(pane.path);
      wanted.push({source, isCopy});
      view.slot = slot;
      if (view.source !== source || !!view.linked !== isCopy) release(view);
    });
    views.forEach((view, i) => {
      if (view.source) return;
      const {source, isCopy} = wanted[i];
      view.source = source;
      view.linked = isCopy ? source.linkedDoc({sharedHist: true}) : null;
      view.cm.swapDoc(view.linked ?? source);
    });
    work.classList.toggle('many', list.length > 1);
    showHead(main, active, list);
    for (const view of views) showHead(view.element, view.slot, list);
    showHandles(list);
    id('split').disabled = list.length >= maxPanes;
    lucide.createIcons();
  }
  function showHead(element, slot, list) {
    const {path, size} = list[slot], head = element.querySelector('.pane-head');
    element.style.order = 2 * slot;
    element.style.flexGrow = size;
    element.classList.toggle('active', element === main);
    head.replaceChildren();
    if (list.length < 2) return;
    const name = button(head, badge(path) + base(path), () => activate(slot));
    name.className = 'pane-name';
    name.title = path;
    name.setAttribute('aria-pressed', element === main);
    const x = button(head, icon('x'), () => close(slot));
    x.title = 'Bereich schließen' + (element === main ? ' (Umschalt+F4)' : '');
    x.setAttribute('aria-label', x.title);
  }

  // Actions
  /// Move the editor to a pane.
  function activate(slot) {
    if (!p.panes?.[slot] || slot === p.pane) { cm.focus(); return; }
    const view = views.find(item => item.slot === slot), previous = p.pane;
    const isSame = p.panes[slot].path === p.active, here = cm.getScrollInfo(), there = view.cm.getScrollInfo();
    p.pane = slot;
    openFile(p.panes[slot].path);
    if (!isSame) return;
    // Both show the same file, each at its own position
    cm.scrollTo(there.left, there.top);
    views.find(item => item.slot === previous)?.cm.scrollTo(here.left, here.top);
  }
  function press(view, event) {
    const {clientX, clientY} = event, top = view.element.lastChild.getBoundingClientRect().top;
    const position = view.cm.coordsChar({left: clientX, top: clientY}, 'window');
    if (!event.button) event.preventDefault();
    event.stopPropagation();
    activate(view.slot);
    if (event.button || id('editor').hidden) return;
    const target = document.elementFromPoint(clientX, clientY);
    // The editor is now below the mouse, so that it can also select text or set a breakpoint.
    // Only the bar for Markdown moves the text, then the click just sets the cursor.
    if (cm.getWrapperElement().contains(target) && Math.abs(main.lastElementChild.getBoundingClientRect().top - top) < 1) {
      const {ctrlKey, shiftKey, altKey, metaKey, detail} = event;
      target.dispatchEvent(new MouseEvent('mousedown', {bubbles: true, cancelable: true, view: window, clientX, clientY, button: 0, buttons: 1, ctrlKey, shiftKey, altKey, metaKey, detail}));
    } else cm.setCursor(position);
  }
  /// Open a file in a new pane on the right of the active one.
  function split(path = p.active) {
    compare?.close();
    const list = p.panes ?? [{path: p.active, size: 1}], active = p.panes ? p.pane : 0;
    if (list.length >= maxPanes) {
      // No space for another one, so the next pane shows the file
      if (path === p.active) return;
      p.pane = (active + 1) % list.length;
      list[p.pane].path = path;
    } else {
      list.splice(active + 1, 0, {path});
      for (const pane of list) pane.size = 1;
      p.panes = list;
      p.pane = active + 1;
    }
    openFile(path);
  }
  /// The file stays open as a tab.
  function close(slot = p.pane) {
    if (!p.panes?.[slot]) return;
    const {path} = p.panes[slot === p.pane ? slot ? slot - 1 : 1 : p.pane];
    p.panes.splice(slot, 1);
    if (slot < p.pane || slot === p.pane && slot) p.pane--;
    limitActive();
    openFile(path);
  }

  // Borders between the panes
  function elementOf(slot) { return slot === p.pane ? main : views.find(view => view.slot === slot).element; }
  function showHandles(list) {
    if (handles.length !== list.length - 1) {
      for (const handle of handles) handle.remove();
      handles = list.slice(1).map((pane, slot) => createHandle(slot));
    }
  }
  function resize(slot, width) {
    const left = elementOf(slot), right = elementOf(slot + 1);
    const total = left.offsetWidth + right.offsetWidth, share = Math.max(minWidth, Math.min(width, total - minWidth)) / total;
    if (total < 2 * minWidth) return;
    const [a, b] = [p.panes[slot], p.panes[slot + 1]], sum = a.size + b.size;
    a.size = sum * share;
    b.size = sum - a.size;
    left.style.flexGrow = a.size;
    right.style.flexGrow = b.size;
  }
  function createHandle(slot) {
    const handle = document.createElement('div');
    handle.className = 'resizer';
    handle.style.order = 2 * slot + 1;
    handle.tabIndex = 0;
    handle.title = 'Ziehen ändert die Breite, Doppelklick macht alle gleich breit';
    for (const [name, value] of [['role', 'separator'], ['aria-orientation', 'vertical'], ['aria-label', 'Breite der Bereiche']]) handle.setAttribute(name, value);
    let start = null;
    handle.onpointerdown = event => {
      if (event.button) return;
      event.preventDefault();
      handle.setPointerCapture(event.pointerId);
      start = {x: event.clientX, width: elementOf(slot).offsetWidth};
      document.body.classList.add('resizing');
    };
    handle.onpointermove = event => { if (start) resize(slot, start.width + event.clientX - start.x); };
    handle.onlostpointercapture = () => {
      start = null;
      document.body.classList.remove('resizing');
      save();
    };
    handle.ondblclick = () => { for (const pane of p.panes) pane.size = 1; sync(); save(); };
    handle.onkeydown = event => {
      const direction = {ArrowLeft: -1, ArrowRight: 1}[event.key];
      if (!direction) return;
      event.preventDefault();
      resize(slot, elementOf(slot).offsetWidth + direction * 24);
      save();
    };
    work.append(handle);
    return handle;
  }
  let isWaiting = false;
  function refresh() {
    if (isWaiting) return;
    isWaiting = true;
    requestAnimationFrame(() => { isWaiting = false; cm.refresh(); for (const view of views) view.cm.refresh(); });
  }
  const observer = new ResizeObserver(refresh);
  observer.observe(id('editor'));

  // Menu for files and directories in the explorer and for tabs
  let menu = null;
  function closeMenu() { menu?.remove(); menu = null; }
  function openMenu(event) {
    const owner = event.target.closest('[data-path], [data-directory]');
    if (!owner) return;
    const {path, directory} = owner.dataset;
    event.preventDefault();
    closeMenu();
    menu = document.createElement('div');
    menu.className = 'file-menu';
    menu.setAttribute('role', 'menu');
    menu.setAttribute('aria-label', path ?? (directory || db.name));
    const add = (name, text, action) => button(menu, icon(name) + text, () => { closeMenu(); action(); }).setAttribute('role', 'menuitem');
    if (directory !== undefined) {
      add('file-plus-2', 'Neue Datei …', () => addFile(directory));
      add('folder-plus', 'Neues Verzeichnis …', () => addDirectory(directory));
      if (isRemovable(directory)) add('folder-minus', 'Leeres Verzeichnis entfernen', () => removeDirectory(directory));
    } else {
      add('file', 'Öffnen', () => { compare?.close(); openFile(path); });
      add('columns-2', 'Daneben öffnen', () => split(path));
      add('git-compare', path === p.active ? 'Vergleichen …' : 'Mit der aktiven Datei vergleichen', () => path === p.active ? compare.open(path) : compare.open(p.active, path));
    }
    document.body.append(menu);
    lucide.createIcons();
    // The keyboard does not give a position
    const box = owner.getBoundingClientRect(), hasPosition = event.clientX || event.clientY;
    menu.style.left = Math.max(0, Math.min(hasPosition ? event.clientX : box.left + 20, innerWidth - menu.offsetWidth - 4)) + 'px';
    menu.style.top = Math.max(0, Math.min(hasPosition ? event.clientY : box.bottom, innerHeight - menu.offsetHeight - 4)) + 'px';
    menu.firstChild.focus();
    menu.onkeydown = keyEvent => {
      const items = [...menu.children], index = items.indexOf(document.activeElement);
      if (keyEvent.key === 'Escape' || keyEvent.key === 'Tab') { closeMenu(); if (owner.isConnected) owner.focus(); }
      else if (keyEvent.key === 'ArrowDown') items[(index + 1) % items.length].focus();
      else if (keyEvent.key === 'ArrowUp') items[(index + items.length - 1) % items.length].focus();
      else return;
      keyEvent.preventDefault();
      keyEvent.stopPropagation();
    };
  }
  for (const name of ['tree', 'tabs']) id(name).addEventListener('contextmenu', openMenu);
  document.addEventListener('pointerdown', event => { if (menu && !menu.contains(event.target)) closeMenu(); }, true);
  addEventListener('blur', closeMenu);
  addEventListener('resize', closeMenu);

  id('split').onclick = () => split();
  document.addEventListener('keydown', event => {
    if (dialog.open || event.ctrlKey || event.altKey || event.metaKey) return;
    if (event.key === 'F4') { if (event.shiftKey) close(); else split(); }
    else if (event.key === 'F6' && p.panes && !compare?.isOpen()) activate((p.pane + (event.shiftKey ? p.panes.length - 1 : 1)) % p.panes.length);
    else return;
    event.preventDefault();
    event.stopPropagation();
  }, true);
  document.addEventListener('fileopen', sync);
  prepare(p.active);
  sync();
  return {prepare, split, close, activate, refresh};
})();
