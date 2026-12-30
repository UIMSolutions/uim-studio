'use strict';
// Static hosting and file:// remain entirely browser-local.
if ('server' in document.documentElement.dataset) {
  const endpoint = '/api/v1/snapshots/';
  const headers = {'X-UIM-Studio':'1'};
  const trigger = button($('.tools'),icon('database'),null);
  trigger.title = 'Lokale Serversicherungen';
  $('.tools').prepend(trigger);
  lucide.createIcons();
  trigger.onclick = async () => {
    const field = modal('Lokale Serversicherungen','Name der Sicherung',name => {
      if (!/^[a-z][a-z0-9-]{0,31}$/.test(name) || name in Object.prototype)
        return 'Bitte einen gültigen Namen wählen.';
      backup(name);
    });
    field.value = db.name;
    field.maxLength = 32;
    confirmButton('Projekt sichern');
    const status = document.createElement('p');
    const list = document.createElement('div');
    body.append(status,list);
    async function backup(name) {
      try {
        const response = await fetch(endpoint+name,{method:'POST',
          headers:{...headers,'Content-Type':'application/json'},body:JSON.stringify(p.files)});
        if (response.status===409) {status.textContent='Name vergeben. Bitte neuen Namen wählen.';return}
        if (response.status!==201) throw Error();
        status.textContent='Projekt gesichert.';
        await refresh();
      } catch { status.textContent='Sicherung fehlgeschlagen. Maximal 1 MiB und 256 Dateien.' }
    }
    async function restore(name) {
      try {
        const response=await fetch(endpoint+encodeURIComponent(name),{headers});
        if (!response.ok) throw Error();
        const files=await response.json();
        if (!Object.hasOwn(files,'source/app.d') || !(Object.hasOwn(files,'dub.json') || Object.hasOwn(files,'dub.sdl')) ||
          Object.entries(files).some(([path,v])=>typeof v!=='string' || path in Object.prototype ||
          !/^[\w-][\w.-]*(\/[\w-][\w.-]*)*$/.test(path))) throw Error();
        let copy=name;
        for(let i=1;copy in db.projects;i++) copy=name.slice(0,22)+'-'+i;
        db.projects[copy]={files,active:'source/app.d',tabs:['source/app.d']};
        selectProject(copy);
      } catch {status.textContent='Sicherung konnte nicht geöffnet werden.'}
    }
    async function refresh() {
      try {
        const response=await fetch(endpoint,{headers});
        if (!response.ok) throw Error();
        const names=await response.json();
        list.replaceChildren();
        list.append(names.length?'Als neues Projekt öffnen':'Noch keine Sicherungen');
        for(const name of names.sort()){
          if(/^[a-z][a-z0-9-]{0,31}$/.test(name)) button(list,icon('copy')+name,()=>restore(name));
        }
        lucide.createIcons();
      } catch {status.textContent='Lokaler Server nicht erreichbar.'}
    }
    await refresh();
  };
}
