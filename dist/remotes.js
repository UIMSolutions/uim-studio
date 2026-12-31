'use strict';
// Projects whose files live somewhere else: in a directory of this computer, on the server together with other
// users, or on GitHub. The browser keeps a copy, so unsaved changes survive. Only an explicit save writes them back.
// item.remote describes the place, item.versions what the copy is based on, item.changed the unsaved files.
if ('server' in document.documentElement.dataset) {
  const {user} = document.documentElement.dataset, hasFolders = 'folders' in document.documentElement.dataset;
  const pollInterval = 10000, minGithubPause = 60000;
  let busy = false, lastGithubCheck = 0;

  async function request(method, path, value) {
    const response = await fetch('/api/v1/' + path, {method, headers: {'X-UIM-Studio': '1', 'Content-Type': 'application/json'},
      body: value === undefined ? undefined : JSON.stringify(value)});
    if (response.status === 401 && user) { flush(); location.href = '/login'; }
    const text = await response.text();
    const result = text ? JSON.parse(text) : null;
    if (!response.ok) throw Object.assign(Error(result?.error ?? 'Status ' + response.status), {status: response.status});
    return result;
  }
  const post = (path, value) => request('POST', path, value);

  /// How to read and write each kind. `read` returns name, files, versions and skipped, or no files if nothing is new.
  const kinds = {
    folder: {
      icon: 'folder',
      title: remote => remote.path,
      same: (a, b) => a.path === b.path,
      read: remote => post('folders/read', {path: remote.path}),
      update: (remote, result) => { remote.path = result.path; },
      write: (remote, changes, force) => post('folders/write', {path: remote.path, changes, force}),
      createDirectory: (remote, directory) => post('folders/directories', {path: remote.path, directory})
    },
    project: {
      icon: 'users',
      title: remote => 'Auf dem Server, Recht: ' + ({read: 'lesen', write: 'bearbeiten', manage: 'verwalten'})[remote.right],
      same: (a, b) => a.id === b.id,
      read: remote => request('GET', 'projects/' + remote.id),
      update: (remote, result) => {
        remote.id = result.id; remote.right = result.right; remote.revision = result.revision;
        remote.canWrite = result.right !== 'read';
      },
      write: (remote, changes, force) => post('projects/' + remote.id + '/write', {changes, force})
    },
    github: {
      icon: 'github',
      title: remote => remote.repository + ' · ' + remote.branch,
      same: (a, b) => a.repository.toLowerCase() === b.repository.toLowerCase() && a.branch === b.branch,
      read: (remote, known) => post('github/read', {repository: remote.repository, branch: remote.branch ?? '', known: known ?? ''}),
      update: (remote, result) => {
        remote.repository = result.repository; remote.branch = result.branch; remote.commit = result.commit;
        if (result.files) remote.canWrite = result.canWrite;
      }
    }
  };

  function report(text) {
    const line = document.createElement('div');
    line.setAttribute('role', 'alert');
    line.textContent = text;
    panel(true);
    id('log').prepend(line);
  }

  /// Take over what has changed at the other place. Unsaved changes stay.
  function merge(project, result) {
    const isShown = project === p, updated = [];
    kinds[project.remote.kind].update(project.remote, result);
    if (!result.files) return;
    const directories = JSON.stringify(project.directories);
    takeDirectories(project, result);
    const isChanged = directories !== JSON.stringify(project.directories);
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
    // GitHub does not tell when a file was changed
    const timeOf = path => project.changed.includes(path) ? project.times?.[path]
      : result.times?.[path] ?? (updated.includes(path) ? undefined : project.times?.[path]);
    project.times = Object.fromEntries(Object.keys(project.files).map(path => [path, timeOf(path)]).filter(([, time]) => time));
    project.tabs = project.tabs.filter(path => Object.hasOwn(project.files, path));
    if (!Object.hasOwn(project.files, project.active)) project.active = project.tabs[0] ?? mainFile(project.files);
    if (!isShown) return;
    save();
    if (!updated.length) { if (isChanged) renderTree(); return; }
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

  /// Only a folder knows its empty directories. The other places keep nothing but files.
  function takeDirectories(project, result) {
    if (project.remote.kind === 'folder') project.directories = result.directories ?? [];
  }

  async function open(remote) {
    const {kind} = remote, result = await kinds[kind].read(remote);
    kinds[kind].update(remote, result);
    let name = Object.keys(db.projects).find(key => {
      const other = db.projects[key].remote;
      return other?.kind === kind && kinds[kind].same(other, remote);
    });
    if (!name) {
      if (!Object.keys(result.files).length) throw Error('Dort gibt es keine Textdateien.');
      name = freeName(result.name);
      const active = mainFile(result.files);
      db.projects[name] = {files: result.files, active, tabs: [active], remote, versions: result.versions, times: result.times ?? {}, changed: []};
      takeDirectories(db.projects[name], result);
    } else {
      merge(db.projects[name], result);
    }
    selectProject(name, true);
    if (result.skipped?.length) {
      report('Nicht geladen und auch beim Bauen nicht vorhanden (' + result.skipped.length
        + ', keine Textdatei, Link, nicht unterstützter Name oder zu groß): ' + result.skipped.slice(0, 20).join(', ')
        + (result.skipped.length > 20 ? ' …' : ''));
    }
  }
  function freeName(wanted) {
    let name = wanted;
    for (let i = 1; name in db.projects || name in Object.prototype; i++) name = wanted.slice(0, 22) + '-' + i;
    return name;
  }

  /// Notice changes of others.
  async function refresh(always = false) {
    const project = p;
    if (!project.remote || busy) return;
    const {kind, commit} = project.remote;
    if (kind === 'github' && !always) {
      // GitHub limits the number of requests
      if (Date.now() - lastGithubCheck < minGithubPause) return;
      lastGithubCheck = Date.now();
    }
    busy = true;
    try {
      const result = await kinds[kind].read(project.remote, always ? undefined : commit);
      if (project === p) flush();
      merge(project, result);
    } catch (error) {
      if (project === p) id('state').textContent = 'Kein Abgleich möglich: ' + error.message;
    } finally { busy = false; }
  }
  async function poll() {
    const project = p;
    if (document.hidden || busy || project.remote?.kind !== 'project') return;
    try {
      const state = await request('GET', 'projects/' + project.remote.id + '/state');
      if (project !== p) return;
      if (state.revision !== project.remote.revision) await refresh();
      else kinds.project.update(project.remote, state);
      cm.setOption('readOnly', !project.remote.canWrite);
    } catch (error) {
      if (project === p) id('state').textContent = 'Kein Abgleich möglich: ' + error.message;
    }
  }
  if (user) setInterval(poll, pollInterval);

  /// Send the unsaved changes.
  /// Params: send = function that gets the changes and returns an object with the new versions
  async function write(project, send) {
    const sent = project.changed.map(file => ({file, content: project.files[file], version: project.versions[file] ?? ''}));
    const result = await send(sent);
    for (const {file, content} of sent) {
      if (Object.hasOwn(result.versions, file)) project.versions[file] = result.versions[file];
      else delete project.versions[file];
      // The user may have continued to type
      if (project.files[file] === content) project.changed = project.changed.filter(path => path !== file);
    }
    save();
    return result;
  }
  /// Ask before changes of others are replaced. Returns false if the user does not want that.
  async function withConflicts(action) {
    try { await action(false); } catch (error) {
      if (error.status !== 409) throw error;
      if (!confirm(error.message + '\n\nMit dem Stand aus dem Studio überschreiben?')) return false;
      await action(true);
    }
    return true;
  }

  function showCommit() {
    const project = p, {remote} = project;
    const field = modal('Commit auf GitHub', 'Beschreibung der Änderung', message => { commit(message); });
    field.maxLength = 500;
    const label = document.createElement('label'), target = document.createElement('input'), status = document.createElement('p');
    label.textContent = 'Branch. Ein neuer Name legt einen Branch an.';
    target.value = remote.branch;
    target.required = true;
    target.maxLength = 200;
    label.append(target);
    const files = document.createElement('p');
    files.textContent = remote.repository + ': ' + project.changed.join(', ');
    status.setAttribute('role', 'alert');
    body.append(label, files, status);
    confirmButton('Commit erstellen');
    async function commit(message) {
      if (busy) return;
      busy = true;
      status.textContent = 'Wird übertragen …';
      try {
        const branch = target.value.trim(), isNew = branch !== remote.branch;
        const isDone = await withConflicts(force => write(project, changes => post('github/commit', {repository: remote.repository,
          branch: remote.branch, target: isNew ? branch : '', message, changes, force})).then(result => {
          remote.branch = result.branch;
          remote.commit = '';
        }));
        if (!isDone) { status.textContent = ''; return; }
        dialog.close();
        save();
        busy = false;
        await refresh(true);
      } catch (error) { status.textContent = error.message; } finally { busy = false; }
    }
  }

  function openFolder() {
    const native = window.webkit?.messageHandlers?.chooseFolder;
    if (native) { dialog.close(); native.postMessage(''); return; }
    ask('Projektordner öffnen', '/home/name/projekt', 4096, path => open({kind: 'folder', path}));
  }
  /// Ask for a text and show errors in the dialog.
  function ask(title, placeholder, maxLength, action) {
    const status = document.createElement('p');
    const field = modal(title, placeholder, value => {
      status.textContent = 'Wird geladen …';
      action(value).catch(error => { status.textContent = error.message; });
    });
    field.maxLength = maxLength;
    status.setAttribute('role', 'alert');
    body.append(status);
    confirmButton('Öffnen');
    return field;
  }
  async function openGithub() {
    const branch = document.createElement('input'), list = document.createElement('div');
    ask('Repository von GitHub öffnen', 'besitzer/name oder Adresse', 300,
      repository => open({kind: 'github', repository, branch: branch.value.trim()}));
    branch.placeholder = 'Branch, leer für den Standard';
    branch.maxLength = 200;
    branch.setAttribute('aria-label', 'Branch');
    body.children[0].after(branch);
    body.append(list);
    try {
      const {github} = await request('GET', 'profile');
      if (!github) { list.textContent = 'Eigene und private Repositorys erscheinen hier mit einem Token im Profil.'; return; }
      for (const item of await request('GET', 'github/repositories'))
        button(list, icon(item.isPrivate ? 'lock' : 'book-open'), () => {
          open({kind: 'github', repository: item.repository, branch: branch.value.trim()})
            .catch(error => { list.prepend(error.message); });
        }).append(item.repository);
      lucide.createIcons();
    } catch (error) { list.textContent = error.message; }
  }
  async function listShared(parent) {
    try {
      for (const item of await request('GET', 'projects')) {
        if (Object.values(db.projects).some(other => other.remote?.id === item.id)) continue;
        button(parent, icon('users') + item.name + ' · von ' + item.owner, () => {
          open({kind: 'project', id: item.id}).catch(error => report(error.message));
        });
      }
      lucide.createIcons();
    } catch (error) { parent.append(error.message); }
  }
  /// Forget the copy in the browser. The original stays.
  function forget() {
    const name = db.name;
    const other = Object.keys(db.projects).find(key => !db.projects[key].remote);
    if (other) selectProject(other);
    else { db.projects['neues-projekt'] = create('neues-projekt'); selectProject('neues-projekt'); }
    delete db.projects[name];
    save();
  }
  const mayDiscard = () => !p.changed.length
    || confirm('Nicht gespeicherte Änderungen gehen verloren: ' + p.changed.join(', '));

  remotes = {
    icon: item => kinds[item.remote.kind].icon,
    title: item => kinds[item.remote.kind].title(item.remote),
    async save() {
      const project = p, {remote} = project;
      if (!remote || !project.changed.length || busy) return;
      if (remote.kind === 'github') { showCommit(); return; }
      busy = true;
      let isDone = false;
      try {
        isDone = await withConflicts(force => write(project, changes => kinds[remote.kind].write(remote, changes, force)));
      } catch (error) {
        report('Speichern fehlgeschlagen: ' + error.message);
      } finally { busy = false; }
      // Others can have changed other files in the meantime
      if (isDone && remote.kind === 'project') refresh();
    },
    /// Create a directory where the project lives, if that place can keep empty ones.
    async createDirectory(path) {
      const {remote} = p;
      if (remote) await kinds[remote.kind].createDirectory?.(remote, path);
    },
    async select(name) {
      try { await open(db.projects[name].remote); } catch (error) {
        dialog.close();
        report('Projekt ' + name + ' konnte nicht geöffnet werden: ' + error.message);
      }
    },
    /// Entries in the list of projects.
    show() {
      const actions = document.createElement('div');
      body.append(actions);
      if (hasFolders) button(actions, icon('folder-open') + 'Ordner öffnen …', openFolder);
      button(actions, icon('github') + 'Von GitHub öffnen …', openGithub);
      if (user) listShared(actions);
      if (!p.remote) return;
      button(actions, icon('refresh-cw') + 'Änderungen verwerfen und neu laden', () => {
        if (!mayDiscard()) return;
        for (const path of p.changed) delete p.versions[path];
        p.changed = [];
        dialog.close();
        refresh(true);
      });
      button(actions, icon('folder-x') + 'Projekt aus dieser Liste entfernen', () => { if (mayDiscard()) forget(); });
    },
    /// Create a project on the server from the current one.
    async publish() {
      flush();
      const result = await post('projects', {name: db.name, files: p.files});
      if (p.remote) { await open({kind: 'project', id: result.id}); return; }
      p.remote = {kind: 'project'};
      p.changed = [];
      p.versions = result.versions;
      kinds.project.update(p.remote, result);
      save();
    },
    async unpublish() {
      if (!confirm('Das Projekt ' + db.name + ' für alle Mitglieder vom Server löschen?')) return;
      await request('DELETE', 'projects/' + p.remote.id);
      // The copy becomes an ordinary project of this browser
      delete p.remote; delete p.versions; delete p.changed;
      save();
    },
    async logout() {
      flush();
      await post('session/logout');
      location.href = '/login';
    }
  };
  document.addEventListener('folderchosen', event => {
    open({kind: 'folder', path: event.detail}).catch(error => report('Ordner konnte nicht geöffnet werden: ' + error.message));
  });
  addEventListener('focus', () => refresh());
  if (p.remote) refresh();
}
