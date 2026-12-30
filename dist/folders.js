'use strict';
// Projects in directories of this computer, see access.folders in the README. The browser keeps a copy of
// the files, so unsaved changes survive the end of the program. Only an explicit save changes the directory.
if ('folders' in document.documentElement.dataset) {
  let busy = false;

  async function request(action, value) {
    const response = await fetch('/api/v1/folders/' + action, {method: 'POST', body: JSON.stringify(value),
      headers: {'X-UIM-Studio': '1', 'Content-Type': 'application/json'}});
    const result = await response.json();
    if (!response.ok) throw Object.assign(Error(result.error), {status: response.status});
    return result;
  }
  function report(text) {
    const line = document.createElement('div');
    line.setAttribute('role', 'alert');
    line.textContent = text;
    panel(true);
    id('log').prepend(line);
  }

  /// Take over what has changed in the directory. Unsaved changes stay.
  function merge(project, result) {
    const isShown = project === p, updated = [];
    for (const path of Object.keys(project.files)) {
      if (Object.hasOwn(result.files, path) || project.changed.includes(path)) continue;
      delete project.files[path];
      delete project.versions[path];
      updated.push(path);
    }
    for (const [path, text] of Object.entries(result.files)) {
      if (project.changed.includes(path)) continue;
      if (Object.hasOwn(project.files, path) && project.versions[path] === result.versions[path]) continue;
      project.files[path] = text;
      project.versions[path] = result.versions[path];
      updated.push(path);
    }
    project.tabs = project.tabs.filter(path => Object.hasOwn(project.files, path));
    if (!Object.hasOwn(project.files, project.active)) project.active = project.tabs[0] ?? mainFile(project.files);
    if (!isShown || !updated.length) return;
    for (const path of updated) {
      if (docs.get(path) !== cm.getDoc() || project.active !== path) { docs.delete(path); continue; }
      const cursor = cm.getCursor(), {left, top} = cm.getScrollInfo();
      syncing = true;
      try { cm.setValue(project.files[path]); } finally { syncing = false; }
      cm.setCursor(cursor);
      cm.scrollTo(left, top);
    }
    openFile(project.active);
    validate();
  }

  async function open(path) {
    const result = await request('read', {path});
    let name = Object.keys(db.projects).find(key => db.projects[key].folder === result.path);
    if (!name) {
      name = result.name;
      for (let i = 1; name in db.projects || name in Object.prototype; i++) name = result.name.slice(0, 22) + '-' + i;
      const active = mainFile(result.files);
      db.projects[name] = {files: result.files, active, tabs: [active], folder: result.path,
        versions: result.versions, changed: []};
    } else {
      merge(db.projects[name], result);
    }
    selectProject(name, true);
    if (result.skipped.length) {
      report('Nicht geladen und auch beim Bauen nicht vorhanden (' + result.skipped.length
        + ', keine Textdatei, Link, nicht unterstützter Name oder zu groß): ' + result.skipped.slice(0, 20).join(', ')
        + (result.skipped.length > 20 ? ' …' : ''));
    }
  }

  /// Notice changes of other programs.
  async function refresh() {
    const project = p;
    if (!project.folder || busy) return;
    busy = true;
    try {
      const result = await request('read', {path: project.folder});
      flush();
      merge(project, result);
    } catch (error) {
      if (project === p) id('state').textContent = 'Ordner nicht lesbar: ' + error.message;
    } finally { busy = false; }
  }

  async function write(force) {
    const project = p, sent = project.changed.map(file => ({file, content: project.files[file],
      version: project.versions[file] ?? ''}));
    const {versions} = await request('write', {path: project.folder, changes: sent, force});
    for (const {file, content} of sent) {
      if (Object.hasOwn(versions, file)) project.versions[file] = versions[file];
      else delete project.versions[file];
      // The user may have continued to type
      if (project.files[file] === content) project.changed = project.changed.filter(path => path !== file);
    }
  }

  folders = {
    async save() {
      if (!p.folder || !p.changed.length || busy) return;
      busy = true;
      try {
        try {
          await write(false);
        } catch (error) {
          if (error.status !== 409) throw error;
          if (!confirm(error.message + '\n\nMit dem Stand aus dem Studio überschreiben?')) return;
          await write(true);
        }
        save();
      } catch (error) {
        report('Speichern im Ordner fehlgeschlagen: ' + error.message);
      } finally { busy = false; }
    },
    async select(name) {
      const project = db.projects[name];
      try {
        await open(project.folder);
      } catch (error) {
        dialog.close();
        report('Projekt ' + name + ' konnte nicht geöffnet werden: ' + error.message);
      }
    },
    /// Entries in the list of projects.
    show() {
      const actions = document.createElement('div');
      body.append(actions);
      button(actions, icon('folder-open') + 'Ordner öffnen …', () => {
        const native = window.webkit?.messageHandlers?.chooseFolder;
        if (native) { dialog.close(); native.postMessage(''); return; }
        modal('Projektordner öffnen', '/home/name/projekt', path => {
          open(path).catch(error => { status.textContent = error.message; });
        }).maxLength = 4096;
        const status = document.createElement('p');
        status.setAttribute('role', 'alert');
        body.append(status);
        confirmButton('Öffnen');
      });
      if (!p.folder) return;
      button(actions, icon('refresh-cw') + 'Änderungen verwerfen und neu laden', () => {
        if (p.changed.length && !confirm('Nicht gespeicherte Änderungen gehen verloren: ' + p.changed.join(', '))) return;
        for (const path of p.changed) delete p.versions[path];
        p.changed = [];
        dialog.close();
        refresh();
      });
      button(actions, icon('folder-x') + 'Ordner aus der Liste entfernen', () => {
        const name = db.name;
        if (p.changed.length && !confirm('Nicht gespeicherte Änderungen gehen verloren: ' + p.changed.join(', '))) return;
        const other = Object.keys(db.projects).find(key => !db.projects[key].folder);
        if (other) selectProject(other);
        else { db.projects['neues-projekt'] = create('neues-projekt'); selectProject('neues-projekt'); }
        delete db.projects[name];
        save();
      });
    }
  };
  document.addEventListener('folderchosen', event => {
    open(event.detail).catch(error => report('Ordner konnte nicht geöffnet werden: ' + error.message));
  });
  addEventListener('focus', refresh);
  refresh();
}
