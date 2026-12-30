'use strict';
// Help and information about the studio. The texts are templates in index.html, so they work without a server.
{
  function present(title, name) {
    $('dialog b').textContent = title;
    $('dialog form').onsubmit = event => event.preventDefault();
    body.replaceChildren(id(name).content.cloneNode(true));
    dialog.classList.toggle('wide', name === 'help-text');
    if (!dialog.open) dialog.showModal();
    body.scrollTop = 0;
  }

  function showHelp() {
    present('Hilfe', 'help-text');
    const field = body.querySelector('input'), empty = body.querySelector('.no-match');
    field.oninput = () => {
      const words = field.value.toLowerCase().split(/\s+/).filter(Boolean);
      let count = 0;
      for (const section of body.querySelectorAll('details')) {
        const isMatch = words.every(word => section.textContent.toLowerCase().includes(word));
        section.hidden = !isMatch;
        section.open = isMatch && words.length > 0;
        if (isMatch && getComputedStyle(section).display !== 'none') count++;
      }
      empty.hidden = count > 0;
    };
    field.focus();
  }
  function showInfo() {
    present('Info', 'info-text');
    const {server, user} = document.documentElement.dataset;
    body.querySelector('[data-mode]').textContent = server === undefined ? 'Statisch, ohne Server'
      : window.webkit?.messageHandlers?.chooseFolder ? 'Desktop'
      : user ? 'Server mit Benutzerkonten' : 'Server für einen Benutzer';
  }
  id('help').onclick = showHelp;
  id('info').onclick = showInfo;
  document.addEventListener('keydown', event => {
    if (event.key !== 'F1' || event.ctrlKey || event.altKey || event.metaKey) return;
    event.preventDefault();
    showHelp();
  });
}
