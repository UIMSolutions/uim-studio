'use strict';
// Widths of the sidebars and keys to hide them.
{
  const root = $('main'), aside = $('aside'), tool = id('tool'), search = id('finder');
  const minimum = {left: 160, right: 300}, minEditor = 220, step = 24;
  const sides = {
    left: {handle: id('resize-left'), panels: [aside]},
    right: {handle: id('resize-right'), panels: [tool, search]}
  };
  const visible = side => sides[side].panels.find(panel => !panel.hidden);
  const widthOf = side => visible(side)?.getBoundingClientRect().width ?? 0;

  /// Keep space for the editor.
  function limit(side, width) {
    const other = widthOf(side === 'left' ? 'right' : 'left');
    const available = root.clientWidth - $('nav').offsetWidth - other - minEditor;
    return Math.round(Math.max(minimum[side], Math.min(width, available)));
  }
  let isWaiting = false;
  function apply() {
    // The stored width stays, in case the window gets larger again
    for (const side of ['left', 'right']) {
      const width = db.widths?.[side];
      if (width) root.style.setProperty('--' + side, limit(side, width) + 'px');
      else root.style.removeProperty('--' + side);
      const {handle} = sides[side];
      handle.hidden = !visible(side);
      handle.setAttribute('aria-valuenow', Math.round(widthOf(side)));
      handle.setAttribute('aria-valuemin', minimum[side]);
      handle.setAttribute('aria-valuemax', limit(side, Infinity));
    }
    if (isWaiting) return;
    isWaiting = true;
    requestAnimationFrame(() => { isWaiting = false; cm.refresh(); });
  }
  function resize(side, width) {
    db.widths = {...db.widths, [side]: width && limit(side, width)};
    apply();
  }

  for (const side of ['left', 'right']) {
    const {handle} = sides[side], sign = side === 'left' ? 1 : -1;
    let start = null;
    handle.onpointerdown = event => {
      if (event.button) return;
      event.preventDefault();
      handle.setPointerCapture(event.pointerId);
      start = {x: event.clientX, width: widthOf(side)};
      document.body.classList.add('resizing');
    };
    handle.onpointermove = event => {
      if (start && event.clientX !== start.x) resize(side, start.width + sign * (event.clientX - start.x));
    };
    handle.onlostpointercapture = () => {
      if (!start) return;
      start = null;
      document.body.classList.remove('resizing');
      save();
    };
    handle.ondblclick = () => { resize(side, 0); save(); };
    handle.onkeydown = event => {
      const direction = {ArrowLeft: -1, ArrowRight: 1}[event.key];
      if (!direction) return;
      event.preventDefault();
      resize(side, widthOf(side) + sign * direction * step);
      save();
    };
  }

  // The right side shows again what was there before
  let last = null;
  function toggleRight() {
    const panel = visible('right');
    if (panel) {
      last = panel;
      if (panel === search) finder.close(); else tool.hidden = true;
      cm.focus();
    } else if (last !== search && id('tool-content').childElementCount) {
      tool.hidden = false;
    } else finder.open();
  }
  function toggleLeft() {
    const hadFocus = aside.contains(document.activeElement);
    sidebar(aside.hidden);
    if (hadFocus) cm.focus();
  }
  document.addEventListener('keydown', event => {
    if (dialog.open || event.ctrlKey || event.altKey || event.metaKey || event.shiftKey) return;
    if (event.key === 'F7') toggleLeft(); else if (event.key === 'F8') toggleRight(); else return;
    event.preventDefault();
    event.stopPropagation();
  }, true);

  const observer = new MutationObserver(apply);
  for (const panel of [aside, tool, search]) observer.observe(panel, {attributes: true, attributeFilter: ['hidden']});
  addEventListener('resize', apply);
  apply();
}
