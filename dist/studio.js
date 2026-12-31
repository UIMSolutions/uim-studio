'use strict';
const $=s=>document.querySelector(s), id=s=>$('#'+s);
const icon=name=>'<i data-lucide="'+name+'"></i>';
function button(parent,html,action){
  const b=document.createElement('button');
  b.innerHTML=html; b.type='button'; b.onclick=action; parent.append(b); return b;
}
const demo=`module app;

import std.stdio : writeln;
import domain.material : Material;

/// Zeigt den verfügbaren Bestand eines Materials.
void main()
{
    auto item = Material("MAT-1001", "Funkgerät", 24);
    writeln(item.name, ": ", item.quantity);

    if (item.available(8))
    {
        writeln("Material verfügbar");
    }
}

unittest
{
    immutable item = Material("MAT-1002", "Antenne", 3);
    assert(item.available(3));
    assert(!item.available(4));
}
`;
function create(name,sample=false){
  const files={'source/app.d':sample?demo:'module app;\n\nimport std.stdio;\n\nvoid main()\n{\n    writeln("Hallo UIM!");\n}\n',
    'dub.json':JSON.stringify({name,targetType:'executable',sourcePaths:['source']},null,4)+'\n',
    'README.md':'# '+name+'\n\nNach dem Entpacken mit DUB und einem D-Compiler:\n\n```sh\ndub test\ndub run\n```\n'};
  if(sample)files['source/domain/material.d']=`module domain.material;

struct Material
{
    string id;
    string name;
    uint quantity;

    bool available(uint requested) const @safe
    {
        return requested <= quantity;
    }
}
`;
  return {files,times:Object.fromEntries(Object.keys(files).map(path=>[path,Date.now()])),active:'source/app.d',tabs:sample?['source/app.d','source/domain/material.d','dub.json']:['source/app.d']};
}
// Users of the same browser must not see each other's projects.
const key='uim-studio-v1'+(document.documentElement.dataset.user?':'+document.documentElement.dataset.user:'');
let db={name:'neko-inventory',projects:{'neko-inventory':create('neko-inventory',true)},font:15};
let writable=true;
try{const data=localStorage.getItem(key); if(data) db=JSON.parse(data)}
catch{writable=false}
// Older versions only knew directories
for(const item of Object.values(db.projects))if(item.folder){item.remote={kind:'folder',path:item.folder};delete item.folder}
let p=db.projects[db.name], folded=new Set(), errors=[], docs=new Map(),mode='output';
const cm=CodeMirror(id('editor'),{theme:'studio',lineNumbers:true,foldGutter:true,foldOptions:{widget:'…'},gutters:['breakpoints','CodeMirror-linenumbers','CodeMirror-foldgutter'],indentUnit:4,tabSize:4,autoCloseBrackets:true,matchBrackets:true,styleActiveLine:true,extraKeys:{Tab:c=>c.somethingSelected()?c.indentSelection('add'):c.replaceSelection('    '),F9:'toggleFold','Shift-F9':'foldAll','Ctrl-F9':'unfoldAll','Cmd-F9':'unfoldAll','Ctrl-S':saveAll,'Cmd-S':saveAll}});
for(const [name,command] of [['fold','foldAll'],['unfold','unfoldAll']])id(name).onclick=()=>{cm.execCommand(command);cm.focus()};
// The server adds projects in other places here, see remotes.js.
let remotes=null, syncing=false;
// Set in panes.js and compare.js.
let panes=null, compare=null;
/// Remember when a file was changed, and that it differs from the original.
function touch(path){(p.times??={})[path]=Date.now();if(p.remote&&!p.changed.includes(path))p.changed.push(path)}
function stored(){
  // The files of other places are read again when they are opened, but not the unsaved changes
  return {...db,projects:Object.fromEntries(Object.entries(db.projects).map(([name,item])=>[name,!item.remote||name===db.name?item:
    {...item,files:Object.fromEntries(Object.entries(item.files).filter(([path])=>item.changed.includes(path)))}]))};
}
function save(){
  try{
    if(!writable)throw Error();
    localStorage.setItem(key,JSON.stringify(stored()));
    id('state').textContent=!p.remote?'Lokal gespeichert':p.remote.canWrite===false?'Nur lesbar':p.changed.length?p.changed.length+' geändert · Strg+S '+({folder:'speichert im Ordner',project:'speichert auf dem Server',github:'erstellt einen Commit'})[p.remote.kind]:({folder:'Im Ordner gespeichert',project:'Auf dem Server gespeichert',github:'Auf dem Stand von '+p.remote.branch})[p.remote.kind];
  }catch{id('state').textContent='Ungespeichert · ZIP exportieren'}
}
/// The user wants to save.
function saveAll(){flush();save();remotes?.save()}
// By file extension. The local server replaces this with its own languages.
let languages={d:{name:'D',mode:'text/x-d',template:'module {module};\n'},json:{name:'JSON',mode:'application/json',template:'{}\n'},md:{name:'Markdown',mode:'text/x-markdown',template:''}};
function language(path){const k=path.split('.').pop();return Object.hasOwn(languages,k)?languages[k]:{name:'Text',mode:'',template:''}}
function lang(path){return language(path).name}
function template(path){return language(path).template.replaceAll('{module}',()=>path.replace(/^source\//,'').replace(/\.\w+$/,'').replaceAll('/','.').replaceAll('-','_'))}
function badge(path){
  const k=lang(path);
  return '<span class="kind '+(k==='JSON'?'json':k==='Markdown'?'md':'')+'">'+(({D:'D',JSON:'{}',Markdown:'M'})[k]||'#')+'</span>';
}
const base=path=>path.split('/').pop();
function documentOf(path){
  if(!docs.has(path)){docs.set(path,new CodeMirror.Doc(p.files[path],language(path).mode||null));showDiagnostics(path)}
  return docs.get(path);
}
function openFile(path,line){
  if(line!==undefined)compare?.close();
  panes?.prepare(path);
  p.active=path;
  if(!p.tabs.includes(path))p.tabs.push(path);
  if(cm.getDoc()!==documentOf(path))cm.swapDoc(documentOf(path));
  if(line!==undefined){cm.setCursor(line,0);cm.scrollIntoView(null,120)}
  id('lang').textContent=lang(path);
  id('crumb').innerHTML=db.name+' › '+path.split('/').join(' › ');
  id('project').innerHTML=icon('box')+db.name+icon('chevron-down');
  id('tabs').replaceChildren();
  for(const file of p.tabs){
    const t=button(id('tabs'),badge(file)+base(file),()=>openFile(file));
    t.title=t.dataset.path=file;
    if(file===path)t.className='on';
    if(p.tabs.length>1){
      const x=document.createElement('span');x.className='close';x.textContent='×';x.title='Tab schließen';
      x.onclick=e=>{e.stopPropagation();p.tabs=p.tabs.filter(f=>f!==file);openFile(file===path?p.tabs.at(-1):path)};
      t.append(x);
    }
  }
  $('#tabs .on').scrollIntoView({block:'nearest',inline:'nearest'});
  renderTree();outline();position();save();cm.focus();
  document.dispatchEvent(new Event('fileopen'));
}
function renderTree(){
  id('tree').replaceChildren();
  const all=directories();
  function folder(path,depth){
    const closed=folded.has(path);
    const b=button(id('tree'),icon(closed?'chevron-right':'chevron-down')+icon(closed?'folder':'folder-open')+(path?base(path):db.name),()=>{
      closed?folded.delete(path):folded.add(path);renderTree();
    });
    b.style.paddingLeft=10+16*depth+'px';b.dataset.directory=path;
    if(closed)return;
    const prefix=path?path+'/':'';
    const paths=Object.keys(p.files).filter(f=>f.startsWith(prefix)).sort();
    const dirs=[...all].filter(f=>f.startsWith(prefix)&&!f.slice(prefix.length).includes('/')).sort();
    for(const dir of dirs)folder(dir,depth+1);
    for(const file of paths.filter(f=>!f.slice(prefix.length).includes('/'))){
      const el=button(id('tree'),badge(file)+base(file),()=>{openFile(file);if(innerWidth<=850)sidebar(false)});
      el.dataset.path=file;el.style.paddingLeft=34+16*depth+'px';if(file===p.active)el.className='on';
    }
  }
  folder('',0);lucide.createIcons();
}
function position(){const c=cm.getCursor();id('pos').textContent='Z '+(c.line+1)+', Sp '+(c.ch+1)}
function outline(){
  id('symbols').replaceChildren();
  if(lang(p.active)==='D')cm.eachLine(l=>{
    const m=l.text.match(/^\s*(module|struct|class|unittest|(?:void|int|bool|string|auto))\b\s*([\w.]*)/);
    if(m&&(['module','struct','class','unittest'].includes(m[1])||l.text.includes('(')&&!l.text.includes('=')))
      button(id('symbols'),icon(m[1]==='module'?'box':m[1]==='unittest'?'flask-conical':'braces')+(m[2]||m[1]),()=>{cm.setCursor(cm.getLineNumber(l),0);cm.focus()});
  });
  lucide.createIcons();
}
/// Path of the package description. Like dub, this prefers JSON.
function recipe(){return 'dub.json' in p.files?'dub.json':'dub.sdl'}
function validate(){
  errors=[];
  const file=recipe(), fail=text=>errors.push({severity:'error',text}), warn=text=>errors.push({severity:'warning',text});
  if(!(file in p.files)){fail('Keine Paketbeschreibung (dub.json oder dub.sdl). Bauen und Analysieren sind nicht möglich.');log();return}
  try{
    // The syntax of SDLang is checked by dub
    const sdl=key=>p.files[file].match(RegExp('^\\s*'+key+'\\s+["`]([^"`]*)["`]','m'))?.[1];
    const manifest=file==='dub.sdl'?{name:sdl('name'),targetType:sdl('targetType')}:JSON.parse(p.files[file]);
    if(typeof manifest?.name!=='string'||!manifest.name.trim())fail(file+' braucht einen Projektnamen.');
    if(!p.remote&&manifest?.targetType!=='executable')fail(file+': Das Studio erwartet targetType „executable“.');
  }catch{fail(file+' enthält ungültiges JSON.')}
  if('dub.json' in p.files&&'dub.sdl' in p.files)warn('dub.json und dub.sdl sind vorhanden. DUB verwendet dub.json.');
  if(!p.remote&&!/\b(?:void|int)\s+main\s*\(/.test(p.files['source/app.d']??''))fail('Kein main-Einstieg in source/app.d erkannt.');
  log();
}
function log(){
  const problems=[...errors,...diagnostics];
  id('issues').textContent='Probleme ('+problems.length+')';
  id('issues').dataset.severity=['error','warning'].find(k=>problems.some(e=>e.severity===k))??'';
  for(const k of ['output','issues'])id(k).classList.toggle('on',mode===k);
  const el=id('log');el.replaceChildren();
  if(mode==='output')el.textContent='› Projektprüfung · '+db.name+'\n  '+recipe()+(p.remote?' (name)':' (name, targetType) · source/app.d (main)')+'\n';
  if(problems.length)for(const e of problems){
    const b=button(el,icon(e.severity==='error'?'circle-x':e.severity==='warning'?'triangle-alert':'info'),()=>{
      if(!e.file)openFile(e.text.startsWith('dub')&&recipe() in p.files?recipe():mainFile(p.files));
      else if(e.file in p.files)openFile(e.file,Math.max(0,e.line-1));
    });
    b.className=e.severity+'-text';b.append((e.file?e.file+':'+e.line+' ':'')+e.text);
  }
  else{const span=document.createElement('span');span.className='good';span.textContent='✓ Keine Auffälligkeiten · lokale Prüfung ohne Compiler';el.append(span)}
  lucide.createIcons();
}
// Messages of the compiler: severity, text, file and line. They stay until the next build.
let diagnostics=[], marks=[];
function setDiagnostics(list){diagnostics=list;showDiagnostics();log()}
/// Show the messages below their lines. Params: only = path of a file that was opened, or nothing for all
function showDiagnostics(only){
  if(!only){for(const clear of marks)clear();marks=[]}
  for(const {severity,text,file,line} of diagnostics){
    const doc=docs.get(file);
    if(!doc||only&&only!==file||line<1||line>doc.lineCount())continue;
    const node=document.createElement('div');node.className='line-message '+severity+'-text';node.textContent=text;node.title=text;
    const handle=doc.addLineClass(line-1,'background','line-'+severity), widget=doc.addLineWidget(handle,node);
    marks.push(()=>{doc.removeLineClass(handle,'background','line-'+severity);widget.clear()});
  }
}
function panel(show){id('panel').hidden=!show;cm.refresh()}
for(const k of ['output','issues'])id(k).onclick=()=>{mode=k;log()};
id('toggle').onclick=()=>panel(id('panel').hidden);
id('hide').onclick=()=>panel(false);
id('check').onclick=()=>{mode='output';panel(true);validate();id('log').prepend(new Date().toLocaleTimeString('de-DE')+' ')};
// Saving and checking the whole project on every key press is slow for large projects.
let pending=0;
function flushLater(){clearTimeout(pending);pending=setTimeout(flush,250)}
function flush(){if(pending){clearTimeout(pending);pending=0;save();outline();validate()}}
cm.on('change',()=>{if(syncing)return;touch(p.active);p.files[p.active]=cm.getValue();flushLater()});
addEventListener('pagehide',flush);
document.addEventListener('visibilitychange',()=>{if(document.hidden)flush()});
/// Change a file from outside of the editor.
function setFile(path,text){
  touch(path);
  p.files[path]=text;
  if(docs.has(path))docs.get(path).setValue(text);
  save();renderTree();validate();
}
/// Replace a file by one with another path. Tabs keep their place.
function replaceFile(path,target,text){
  flush();
  const isActive=p.active===path||p.active===target;
  touch(path);touch(target);
  delete p.files[path];if(path!==target)delete p.times[path];p.files[target]=text;
  docs.delete(path);docs.delete(target);
  for(const pane of p.panes??[])if(pane.path===path)pane.path=target;
  p.tabs=[...new Set(p.tabs.map(f=>f===path?target:f))];
  if(isActive)openFile(target);else openFile(p.active);
  validate();
}
cm.on('cursorActivity',position);
id('save').onclick=()=>{saveAll();if(id('state').textContent==='Lokal gespeichert')id('state').textContent+=' ✓'};
function sidebar(show){$('aside').hidden=!show;id('files').classList.toggle('on',show);cm.refresh()}
id('files').onclick=()=>sidebar($('aside').hidden);
const dialog=$('dialog'), body=id('body');
id('cancel').onclick=()=>dialog.close();
function modal(title,placeholder,submit){
  $('dialog b').textContent=title;body.replaceChildren();dialog.classList.remove('wide');
  const field=document.createElement('input');field.placeholder=placeholder;field.required=true;field.maxLength=120;
  field.oninput=()=>field.setCustomValidity('');body.append(field);
  $('dialog form').onsubmit=e=>{e.preventDefault();const error=submit(field.value.trim());if(error){field.setCustomValidity(error);field.reportValidity()}};
  dialog.showModal();return field;
}
function confirmButton(label){const b=button(body,label,null);b.type='submit';b.className='primary'}
/// All directories: those of the files, and the ones that were created without a file.
function directories(){
  const all=new Set();
  const add=path=>{for(;path;path=path.includes('/')?path.slice(0,path.lastIndexOf('/')):'')all.add(path)};
  for(const file of Object.keys(p.files))if(file.includes('/'))add(file.slice(0,file.lastIndexOf('/')));
  for(const path of p.directories??[])add(path);
  return all;
}
/// Whether a new file or directory can have this path.
function isFree(path){
  return /^[a-zA-Z0-9_][\w.-]*(\/[a-zA-Z0-9_][\w.-]*)*$/.test(path)&&!(path in Object.prototype)&&!directories().has(path)
    &&!Object.keys(p.files).some(f=>f===path||path.startsWith(f+'/'));
}
/// Params: parent = directory that is already filled in, or nothing
function addFile(parent=''){
  const field=modal('Neue Datei','source/domain/order.d',path=>{
    if(!isFree(path))return 'Ungültiger oder bereits belegter Pfad.';
    p.files[path]=template(path);touch(path);folded.clear();dialog.close();compare?.close();openFile(path);
  });
  if(parent)field.value=parent+'/';
  confirmButton('Datei anlegen');
}
function addDirectory(parent=''){
  const project=p, status=document.createElement('p');
  const field=modal('Neues Verzeichnis','source/domain',value=>{
    const path=value.replace(/\/+$/,'');
    if(!isFree(path))return 'Ungültiger oder bereits belegter Pfad.';
    status.textContent='';
    Promise.resolve(remotes?.createDirectory(path)).then(()=>{
      project.directories=[...new Set([...project.directories??[],path])];
      if(project===p){folded.clear();dialog.close();save();renderTree();[...id('tree').children].find(b=>b.dataset.directory===path)?.focus()}
    }).catch(error=>{status.textContent=error.message});
  });
  if(parent)field.value=parent+'/';
  status.setAttribute('role','alert');body.append(status);
  if(p.remote&&p.remote.kind!=='folder')body.append((p.remote.kind==='github'?'GitHub':'Der Server')+' speichert keine leeren Verzeichnisse. Übertragen wird es mit der ersten Datei darin.');
  confirmButton('Verzeichnis anlegen');
}
/// Whether a directory only exists in the studio and has no content.
function isRemovable(path){
  return p.remote?.kind!=='folder'&&(p.directories??[]).includes(path)&&![...Object.keys(p.files),...p.directories].some(other=>other.startsWith(path+'/'));
}
function removeDirectory(path){
  // The directories above stay, even if they were created together with this one
  const parent=path.includes('/')?[path.slice(0,path.lastIndexOf('/'))]:[];
  p.directories=[...new Set([...p.directories.filter(other=>other!==path),...parent])];save();renderTree();
}
id('add').onclick=()=>addFile();
id('add-directory').onclick=()=>addDirectory();
/// Params: isFresh = whether the files have just been read from their place
function selectProject(name,isFresh=false){
  flush();
  if(db.projects[name].remote&&!isFresh){remotes?.select(name);return}
  dialog.close();diagnostics=[];marks=[];db.name=name;p=db.projects[name];docs.clear();folded.clear();openFile(p.active);validate();
  cm.setOption('readOnly',p.remote?.canWrite===false&&p.remote.kind==='project');
  document.dispatchEvent(new Event('projectchange'));
}
/// The file that is shown first.
function mainFile(files){
  return 'source/app.d' in files?'source/app.d':Object.keys(files).filter(f=>f.endsWith('.d')).sort()[0]??['dub.json','dub.sdl','README.md'].find(f=>f in files)??Object.keys(files).sort()[0];
}
function addProject(name,files){
  db.projects[name]={files,times:Object.fromEntries(Object.keys(files).map(path=>[path,Date.now()])),active:mainFile(files),tabs:[mainFile(files)]};selectProject(name);
}
// The local server adds a choice of templates here.
let chooseTemplate=null;
function showProjects(selected){
  let choice=null;
  const field=modal('Lokale Projekte','neues-projekt',name=>{
    if(!/^[a-z][a-z0-9-]{0,31}$/.test(name)||name in db.projects)return 'Freien Namen mit Kleinbuchstaben, Zahlen und Bindestrichen wählen.';
    if(choice)choice.create(name);else{db.projects[name]=create(name);selectProject(name)}
  });
  field.setAttribute('aria-label','Projektname');
  if(chooseTemplate)choice=chooseTemplate(selected);
  confirmButton('Projekt anlegen');body.append(document.createElement('hr'));
  remotes?.show();
  for(const [name,item] of Object.entries(db.projects))button(body,icon(item.remote&&remotes?remotes.icon(item):'box')+name,()=>selectProject(name)).title=item.remote&&remotes?remotes.title(item):'';
  lucide.createIcons();
}
id('spaces').onclick=id('project').onclick=()=>showProjects();
function font(){document.documentElement.style.setProperty('--code-size',db.font+'px');cm.refresh();panes?.refresh()}
id('settings').onclick=()=>{
  const f=modal('Schriftgröße in Pixeln','12 bis 24',v=>{db.font=Number(v);font();save();dialog.close()});
  f.type='number';f.min=12;f.max=24;f.value=db.font;confirmButton('Übernehmen');
};
id('zip').onclick=()=>{
  const entries=Object.fromEntries(Object.entries(p.files).map(([path,src])=>[db.name+'/'+path,fflate.strToU8(src)]));
  for(const path of directories())if(!Object.keys(p.files).some(f=>f.startsWith(path+'/')))entries[db.name+'/'+path+'/']=new Uint8Array();
  const a=document.createElement('a');a.download=db.name+'.zip';a.href=URL.createObjectURL(new Blob([fflate.zipSync(entries)],{type:'application/zip'}));a.click();setTimeout(()=>URL.revokeObjectURL(a.href),30000);
};
sidebar(innerWidth>850);font();openFile(p.active);validate();
