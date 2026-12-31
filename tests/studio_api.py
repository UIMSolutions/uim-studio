"""Tests languages, compilers, debugger, analysis and documentation of the built server.

Needs dub, gcc, gdb, Bubblewrap and at least one D compiler. STUDIO_TEST_COMPILERS lists the
compilers that must work, separated by commas. Default: all that the server can use.
STUDIO_TEST_PROGRAM is the server to test, by default bin/uim-studio.
"""
import html
import http.client
import json
import os
from pathlib import Path
import socket
import subprocess
import tempfile
import time
from urllib.parse import urlencode

root = Path(__file__).resolve().parents[1]
program = os.environ.get('STUDIO_TEST_PROGRAM', root / 'bin/uim-studio')
with socket.socket() as probe:
    probe.bind(('127.0.0.1', 0))
    port = probe.getsockname()[1]


def request(status, method, path, body=None, form=False, extra=None, port=port):
    headers = {'X-UIM-Studio': '1',
               'Content-Type': 'application/x-www-form-urlencoded' if form else 'application/json'}
    headers.update(extra or {})
    if body is not None:
        body = urlencode(body) if form else json.dumps(body)
    conn = http.client.HTTPConnection('127.0.0.1', port, timeout=60)
    try:
        conn.request(method, path, body, headers)
        response = conn.getresponse()
        data = response.read().decode()
        assert response.status == status, (method, path, response.status, data[:800])
        return json.loads(data) if response.getheader('Content-Type', '').startswith('application/json') else data
    finally:
        conn.close()


APP = '''module app;

import std.stdio;
import shapes.circle : area;

int unusedHelper() { return 1; }

void main(string[] args)
{
    string name = readln();
    writeln("Hallo ", name, args[1 .. $]);
    int size = area(3);
    writeln(size);
}
'''
CIRCLE = '''/// Rechnet mit Kreisen.
module shapes.circle;

/// Fläche ohne Pi.
/// Params:
///   radius = der Radius
/// Returns: das Quadrat
int area(int radius)
{
    int square = radius * radius;
    return square;
}

unittest { assert(area(2) == 4); }
'''
files = {
    'source/app.d': APP,
    'source/shapes/circle.d': CIRCLE,
    'dub.json': json.dumps({'name': 'demo', 'targetType': 'executable'}),
}


# Flatpak apps can only pass on the network that they have themselves
ANY_NETWORK = None if Path('/.flatpak-info').exists() else 'network'

SANDBOX = 'Flatpak-Portal' if Path('/.flatpak-info').exists() else 'Bubblewrap'


def project(**changes):
    return {'name': 'demo', 'files': {**files, **changes.pop('files', {})}, **changes}


def test_guard():
    for path in ('/ui/analysis', '/api/v1/builds'):
        request(403, 'POST', path, {}, extra={'X-UIM-Studio': '0'})
        request(403, 'POST', path, {}, extra={'Origin': 'http://evil.invalid'})
        request(403, 'POST', path, {}, extra={'Host': 'evil.invalid'})
    request(400, 'POST', '/api/v1/analysis', {'name': 'demo', 'files': {'../x': ''}})
    request(400, 'POST', '/api/v1/analysis', {'name': '../x', 'files': files})
    request(404, 'GET', '/api/v1/unknown')
    assert 'data-server' in request(200, 'GET', '/')
    assert request(200, 'GET', '/api/v1/sandbox') == {'name': SANDBOX, 'isActive': True, 'network': False,
                                                      'read': [], 'write': []}


def test_languages():
    api = '/api/v1/languages'
    count = len(request(200, 'GET', api))
    c = {'id': 'c', 'name': 'C <99>', 'extensions': ['c'], 'editorMode': '', 'fileTemplate': '// {module}'}
    request(201, 'POST', api, c)
    request(409, 'POST', api, c)
    request(409, 'POST', api, {**c, 'id': 'other', 'extensions': ['d']})
    request(400, 'POST', api, {**c, 'id': '../c'})
    assert request(200, 'PUT', api + '/c', {**c, 'extensions': ['c', 'h']})['extensions'] == ['c', 'h']
    form = {'project': 'demo', 'files': json.dumps(files)}
    page = request(200, 'POST', '/ui/languages', form, form=True)
    assert 'C &lt;99&gt;' in page and '<99>' not in page
    page = request(200, 'POST', '/ui/languages/save',
                   {**form, 'isNew': 'true', 'id': 'zig', 'name': 'Zig', 'extensions': '.zig, zon'}, form=True)
    assert 'Zig gespeichert' in page
    assert request(200, 'GET', api)[-1]['extensions'] == ['zig', 'zon']
    request(200, 'POST', '/ui/languages/remove', {**form, 'id': 'zig'}, form=True)
    request(409, 'DELETE', api + '/d')
    request(200, 'DELETE', api + '/c')
    request(404, 'DELETE', api + '/c')
    assert len(request(200, 'GET', api)) == count


def test_snippets():
    api = '/api/v1/snippets'
    count = len(request(200, 'GET', api))
    log = {'id': 'log', 'name': 'Log <1>', 'language': 'd', 'prefix': 'log', 'text': 'log("${1:x}");\n'}
    request(201, 'POST', api, log)
    request(409, 'POST', api, log)
    request(409, 'POST', api, {**log, 'id': 'log-2'})
    request(400, 'POST', api, {**log, 'id': 'log-2', 'language': 'zig'})
    assert request(200, 'PUT', api + '/log', {**log, 'language': ''})['language'] == ''
    form = {'project': 'demo', 'files': json.dumps(files)}
    page = request(200, 'POST', '/ui/snippets', form, form=True)
    assert 'Log &lt;1&gt;' in page and '<1>' not in page
    page = request(200, 'POST', '/ui/snippets/save', {**form, 'isNew': 'true', 'id': 'two', 'name': 'Two', 'language': 'd',
                                                      'prefix': 'two', 'text': 'a\r\n\tb'}, form=True)
    assert 'Two gespeichert' in page
    assert request(200, 'GET', api)[-1]['text'] == 'a\n\tb'
    page = request(200, 'POST', '/ui/snippets/edit', {**form, 'id': 'two'}, form=True)
    assert 'a\n\tb</textarea>' in html.unescape(page)
    request(200, 'POST', '/ui/snippets/remove', {**form, 'id': 'two'}, form=True)
    request(409, 'DELETE', api + '/d-main')
    request(200, 'DELETE', api + '/log')
    request(404, 'DELETE', api + '/log')
    assert len(request(200, 'GET', api)) == count


def test_templates():
    api = '/api/v1/templates'
    count = len(request(200, 'GET', api))
    mine = {'id': 'mine', 'name': 'Mine', 'files': {'dub.sdl': 'name "{{name}}"', 'source/app.d': 'module {{module}};'}}
    request(201, 'POST', api, mine)
    request(409, 'POST', api, mine)
    request(400, 'POST', api, {**mine, 'id': 'other', 'files': {'source/app.d': ''}})
    request(400, 'POST', api, {**mine, 'id': 'other', 'files': {**mine['files'], '../x': ''}})
    result = request(200, 'POST', api + '/mine/projects', {'name': 'my-app'})
    assert result == {'name': 'my-app', 'files': {'dub.sdl': 'name "my-app"', 'source/app.d': 'module my_app;'}}
    request(400, 'POST', api + '/mine/projects', {'name': '../x'})
    # The view stores the current project and keeps the files when only the name changes
    form = {'project': 'demo', 'files': json.dumps(files)}
    page = request(200, 'POST', '/ui/templates/save', {**form, 'isNew': 'true', 'id': 'own', 'name': 'Own'}, form=True)
    assert 'Own gespeichert' in page
    stored = request(200, 'GET', api + '/own')['files']
    assert json.loads(stored['dub.json'])['name'] == '{{name}}' and stored['source/app.d'] == APP
    other = {**form, 'files': json.dumps({**files, 'source/app.d': ''}), 'isNew': 'false', 'id': 'own', 'name': 'New'}
    request(200, 'POST', '/ui/templates/save', other, form=True)
    assert request(200, 'GET', api + '/own') == {'id': 'own', 'name': 'New', 'description': '', 'isBuiltIn': False,
                                                 'files': stored}
    request(200, 'POST', '/ui/templates/save', {**other, 'replaceFiles': 'true'}, form=True)
    assert request(200, 'GET', api + '/own')['files']['source/app.d'] == ''
    request(200, 'POST', '/ui/templates/remove', {**form, 'id': 'own'}, form=True)
    request(409, 'DELETE', api + '/console')
    request(200, 'DELETE', api + '/mine')
    request(404, 'GET', api + '/mine')
    assert len(request(200, 'GET', api)) == count


def test_recipes():
    api = '/api/v1/recipes'
    result = request(200, 'POST', api, project(format='sdl'))
    assert result['file'] == 'dub.sdl' and 'name "demo"' in result['content'], result
    converted = {**{path: text for path, text in files.items() if path != 'dub.json'}, 'dub.sdl': result['content']}
    back = request(200, 'POST', api, {'name': 'demo', 'files': converted, 'format': 'json'})
    assert back['file'] == 'dub.json' and json.loads(back['content']) == json.loads(files['dub.json']), back
    request(409, 'POST', api, project(format='json'))
    request(400, 'POST', api, project(format='xml'))
    error = request(400, 'POST', api, {'name': 'demo', 'files': {**converted, 'dub.sdl': 'name "x'}, 'format': 'json'})
    assert 'dub.sdl' in error['error'], error
    return converted


def test_analysis():
    report = request(200, 'POST', '/api/v1/analysis', project())
    modules = {item['name']: item for item in report['modules']}
    assert modules['app']['imports'] == ['shapes.circle'] and modules['app']['externalImports'] == ['std.stdio']
    assert modules['shapes.circle']['importedBy'] == ['app']
    found = {item['name']: item for item in report['declarations']}
    assert found['unusedHelper']['usage'] == 'unused'
    assert {'file': 'source/app.d', 'line': 12} in found['area']['locations']
    page = request(200, 'POST', '/ui/analysis',
                   {'project': 'demo', 'files': json.dumps(files), 'usage': 'unused'}, form=True)
    assert 'unusedHelper' in page and '>area<' not in page
    # Broken and deeply nested code must not stop the server
    for code in ('void f( {', '"', '/*', 'int a = ' + '(' * 20000 + '1' + ')' * 20000 + ';',
                 'int a = ' + '1 ~ ' * 20000 + '1;', '{' * 20000, 'int a = ' + '- ' * 50000 + '1;',
                 'int a = ' + '- ' * 4900 + '1;', 'int a = ' + '1 ~ ' * 2400 + '1;', 'int a = ' + '(' * 199 + '1;',
                 'void f() { ' + 'if (a) b; else ' * 4900 + 'c; }', 'void f() ' + '{' * 199, 'int a = b' + '()' * 2400 + ';'):
        request(200, 'POST', '/api/v1/analysis', project(files={'source/bad.d': code}))


def test_documentation():
    text = request(200, 'POST', '/api/v1/documentation', project())
    for part in ('## shapes.circle', 'Fläche ohne Pi.', '| radius | der Radius |', '**Returns**', 'int area(int radius)'):
        assert part in text, (part, text)
    page = request(200, 'POST', '/ui/documentation', {'project': 'demo', 'files': json.dumps(files)}, form=True)
    assert 'Kommentar einfügen' in page and 'das Quadrat' in page


WORK = """module app;
import std.stdio;
int fib(int n) { return n < 2 ? n : fib(n - 1) + fib(n - 2); }
struct Store
{
    int[] items;
    void add(int item) { items ~= item; }
}
void main(string[] args)
{
    Store store;
    foreach (i; 0 .. 5000) store.add(i);
    writeln(fib(27), " ", store.items.length, readln());
}
"""


def test_performance(compiler):
    def measure(status, path, code=WORK, **changes):
        return request(status, 'POST', '/api/v1/' + path, project(files={'source/app.d': code}, **changes))

    [result] = measure(200, 'benchmarks', compilers=[compiler], runs=5, input='x')
    assert len(result['samples']) == 5 and result['exitCode'] == 0 and not result['isTimeout'], result
    assert 0 < result['fastest'] <= result['median'] < 5e6, result
    # The measured time belongs to the program and not to the sandbox
    [result] = measure(200, 'benchmarks', compilers=[compiler], runs=3, code="""import core.thread;
void main() { Thread.sleep(100.msecs); }""")
    assert 100_000 <= result['fastest'] < 150_000, result
    [result] = measure(200, 'benchmarks', compilers=[compiler], code='int main() { return 3; }')
    assert result['exitCode'] == 3 and result['samples'] == [], result
    [result] = measure(200, 'benchmarks', compilers=[compiler], code='void main() { x; }')
    assert result['build']['exitCode'] != 0, result
    for runs in (2, 101, -1, 2 ** 40, 'x'):
        measure(400, 'benchmarks', compilers=[compiler], runs=runs)
    measure(400, 'benchmarks', compilers=[])

    if compiler not in ('dmd', 'ldc2'):
        for kind in ('time', 'memory'):
            assert 'kein Profil' in measure(400, 'profiles', compiler=compiler, kind=kind)['error']
        return
    profile = measure(200, 'profiles', compiler=compiler, kind='time')
    top = profile['entries'][0]
    assert 'app.fib' in top['name'] and top['count'] in (635620, 635621) and .5 < top['share'] <= 1, top
    assert (top['file'], top['line']) == ('source/app.d', 3), top
    main = next(item for item in profile['entries'] if item['name'] == 'main')
    assert main['file'] == 'source/app.d' and main['line'] == 9 and main['totalShare'] == 1 and main['count'] == 1, main
    measure(400, 'profiles', compiler=compiler, kind='other')
    if compiler == 'dmd':
        profile = measure(200, 'profiles', compiler=compiler, kind='memory')
        entry = next(item for item in profile['entries'] if item['name'] == 'app.Store.add')
        assert (entry['file'], entry['line'], entry['type']) == ('source/app.d', 7, 'int[]'), entry
    else:
        assert 'DMD' in measure(400, 'profiles', compiler=compiler, kind='memory')['error']
    # Links to files outside of the project are not followed
    link = 'import std.file; void main() { symlink("/etc/passwd", "%s"); import core.stdc.stdlib; _Exit(0); }'
    for kind, name in (('time', 'trace.log'), ('memory', 'profilegc.log')):
        assert 'root' not in str(measure(400, 'profiles', compiler=compiler, kind=kind, code=link % name))


ACCESS = """import std.exception, std.file, std.socket, std.stdio;
void main(string[] args)
{
    foreach (path; args[1 .. 3])
    {
        writeln(collectException(readText(path ~ "/file")) is null ? "read" : "hidden");
        writeln(collectException(std.file.write(path ~ "/new", "x")) is null ? "written" : "refused");
    }
    try { new TcpSocket(new InternetAddress("127.0.0.1", cast(ushort) %d)); writeln("network"); }
    catch (Exception) writeln("offline");
}
"""


def test_access(work, compiler):
    """Programs get local resources only if the configuration and the request allow it."""
    folders = [work / 'readable', work / 'writable']
    for folder in folders:
        folder.mkdir()
        (folder / 'file').write_text('x')
    with socket.socket() as probe:
        probe.bind(('127.0.0.1', 0))
        other = probe.getsockname()[1]
    token = 'secret-secret-secret'
    env = {**os.environ, 'STUDIO_PORT': str(other), 'STUDIO_TOKEN': token, 'STUDIO_ACCESS_NETWORK': 'true',
           'STUDIO_ACCESS_READ': str(folders[0]), 'STUDIO_ACCESS_WRITE': str(folders[1])}
    server = subprocess.Popen([program], cwd=work, env=env)
    try:
        for attempt in range(60):
            try:
                request(401, 'GET', '/', port=other)
                break
            except ConnectionRefusedError:
                time.sleep(.1)
        for headers in ({}, {'Authorization': 'Bearer wrong'}, {'Authorization': 'Bearer ' + token[:-1] + 'x'},
                        {'Cookie': f'uim-studio-{other}=wrong'}):
            for path in ('/', '/studio.js', '/api/v1/sandbox'):
                request(401, 'GET', path, extra=headers, port=other)
        request(401, 'GET', '/?token=wrong', port=other)
        conn = http.client.HTTPConnection('127.0.0.1', other)
        conn.request('GET', '/?token=' + token)
        response = conn.getresponse()
        cookie = response.getheader('Set-Cookie')
        assert response.status == 302 and response.getheader('Location').endswith('/'), response.status
        assert 'HttpOnly' in cookie and 'SameSite=Strict' in cookie, cookie
        conn.close()
        assert 'data-server' in request(200, 'GET', '/', extra={'Cookie': cookie.split(';')[0]}, port=other)
        bearer = {'Authorization': 'Bearer ' + token}
        status = request(200, 'GET', '/api/v1/sandbox', extra=bearer, port=other)
        assert status['isActive'] and status['network'] and status['read'] == [str(folders[0])], status

        body = project(compiler=compiler, action='run', arguments=[str(folder) for folder in folders],
                       files={'source/app.d': ACCESS % other})
        for access, expected in ((False, ['hidden', 'refused', 'hidden', 'refused', 'offline']),
                                 (True, ['read', 'refused', 'read', 'written', ANY_NETWORK])):
            result = request(200, 'POST', '/api/v1/builds', {**body, 'access': access}, extra=bearer, port=other)
            output = result['program']['output'].split()
            assert output == expected or expected[-1] is None and output[:-1] == expected[:-1], result
        assert (folders[1] / 'new').read_text() == 'x' and not (folders[0] / 'new').exists()
    finally:
        server.terminate()
        server.wait(timeout=5)
    # The own data must not become accessible
    env['STUDIO_ACCESS_WRITE'] = str(work)
    assert subprocess.run([program], cwd=work, env=env, stderr=subprocess.DEVNULL, timeout=10).returncode == 64


FOLDERS = 'studio-folders-secret'


def test_folders(work):
    """Projects in directories of the computer."""
    request(503, 'POST', '/api/v1/folders/read', {'path': str(work)})
    with socket.socket() as probe:
        probe.bind(('127.0.0.1', 0))
        other = probe.getsockname()[1]
    folder = work / 'My Project'
    (folder / 'source').mkdir(parents=True)
    (folder / 'dub.sdl').write_text('name "demo"\n')
    (folder / 'source/lib.d').write_text('module lib;\n')
    (folder / 'image.png').write_bytes(b'\x89PNG\0')
    (folder / 'secret').symlink_to('/etc/passwd')
    server = subprocess.Popen([program], cwd=work, env={**os.environ, 'STUDIO_PORT': str(other),
                                                        'STUDIO_TOKEN': FOLDERS, 'STUDIO_ACCESS_FOLDERS': 'true'})

    def call(status, action, extra=None, **body):
        return request(status, 'POST', '/api/v1/folders/' + action, body, port=other,
                       extra={'Authorization': 'Bearer ' + FOLDERS} if extra is None else extra)

    try:
        for attempt in range(60):
            try:
                call(401, 'read', extra={}, path=str(folder))
                break
            except ConnectionRefusedError:
                time.sleep(.1)
        read = call(200, 'read', path=str(folder))
        assert read['times']['source/lib.d'] == int((folder / 'source/lib.d').stat().st_mtime) * 1000, read
        assert read['name'] == 'my-project' and sorted(read['files']) == ['dub.sdl', 'source/lib.d'], read
        assert read['skipped'] == ['image.png', 'secret'], read
        call(400, 'read', path='relative')
        call(400, 'read', path=str(folder / 'source'))
        call(404, 'read', path=str(folder / 'missing'))
        change = {'file': 'source/lib.d', 'content': 'module lib; int a;\n', 'version': read['versions']['source/lib.d']}
        versions = call(200, 'write', path=str(folder), changes=[change])['versions']
        assert (folder / 'source/lib.d').read_text() == change['content']
        assert versions == {'source/lib.d': call(200, 'read', path=str(folder))['versions']['source/lib.d']}
        (folder / 'source/lib.d').write_text('// other\n')
        change['content'] = '// mine\n'
        assert 'source/lib.d' in call(409, 'write', path=str(folder), changes=[change])['error']
        assert (folder / 'source/lib.d').read_text() == '// other\n'
        call(200, 'write', path=str(folder), changes=[change], force=True)
        assert (folder / 'source/lib.d').read_text() == '// mine\n'
        for file in ('../x', '/tmp/x', '.git/config', 'secret'):
            call(400, 'write', path=str(folder), changes=[{'file': file, 'content': 'x'}], force=True)
        # Directories are created at once and listed without files
        call(201, 'directories', path=str(folder), directory='docs/images')
        assert (folder / 'docs/images').is_dir()
        assert call(200, 'read', path=str(folder))['directories'] == ['docs', 'docs/images', 'source']
        for directory in ('docs', '../x', '/tmp/x', '.git', 'secret/x', 'dub.sdl', ''):
            call(400, 'directories', path=str(folder), directory=directory)
        call(401, 'directories', extra={}, path=str(folder), directory='x')
        # A change without content removes the file
        versions = call(200, 'read', path=str(folder))['versions']
        call(200, 'write', path=str(folder), changes=[{'file': 'source/lib.d', 'version': versions['source/lib.d']}])
        assert not (folder / 'source/lib.d').exists()
        assert 'data-folders' in request(200, 'GET', '/', extra={'Authorization': 'Bearer ' + FOLDERS}, port=other)
    finally:
        server.terminate()
        server.wait(timeout=5)


VALUES = """module app;
import std.json, std.stdio;
struct Point { int x; string label; }
class Item { int id = 7; }
class Order : Item { Point where; Point[] points; int[string] stock; Order parent; JSONValue data; }
void show(Item item)
{
    int count = 1;
    count++;
    (cast(Order) item).where.x = 5;
    writeln(count, item.id);
}
void main()
{
    auto order = new Order;
    order.where = Point(1, "Grüße");
    order.points = [Point(2, "b")];
    order.stock = ["x": 3];
    order.parent = order;
    order.data = parseJSON(`{"name":"Fünk","list":[1,2.5,true,null]}`);
    show(order);
}
"""


def test_values(compiler):
    """Fields of structs and classes, JSON and watched values."""
    watches = ['count', 'item.where', 'item.data["list"][1]', 'item.stock["x"]', 'missing']
    state = request(201, 'POST', '/api/v1/debug', project(compiler=compiler, files={'source/app.d': VALUES},
                                                          breakpoints=['source/app.d:9'], watches=watches))
    path = f'/api/v1/debug/{state["session"]}/'
    [item] = [item for item in state['variables'] if item['name'] == 'item']
    fields = {field['name']: field for field in item['fields']}
    # The variable has the type of the base class
    assert item['value'] == 'app.Order' and fields['id']['value'] == '7', item
    assert fields['where']['fields'] == [{'name': 'x', 'value': '1'}, {'name': 'label', 'value': '"Grüße"'}], item
    assert fields['points']['fields'][0]['fields'][0] == {'name': 'x', 'value': '2'}, item
    assert fields['stock']['value'] == '["x": 3]' and 'fields' not in fields['parent'], item
    assert json.loads(fields['data']['value']) == {'name': 'Fünk', 'list': [1, 2.5, True, None]}, item
    found = {item['name']: item for item in state['watches']}
    assert list(found) == watches and found['count']['value'] == '1' and found['missing']['isMissing'], found
    assert found['item.data["list"][1]']['value'] == '2.5' and found['item.stock["x"]']['value'] == '3', found
    assert not any(item['isChanged'] for item in state['watches']), found
    found = {item['name']: item for item in request(200, 'POST', path + 'next')['watches']}
    assert found['count']['value'] == '2' and found['count']['isChanged'] and not found['item.where']['isChanged'], found
    found = {item['name']: item for item in request(200, 'POST', path + 'next')['watches']}
    assert found['item.where']['isChanged'] and not found['count']['isChanged'], found
    state = request(200, 'PUT', path + 'watches', {'watches': ['item.id']})
    assert [(item['name'], item['value']) for item in state['watches']] == [('item.id', '7')], state
    for bad in ('count = 3', 'show(item)', 'a\n-gdb-exit', '$_exit'):
        request(400, 'PUT', path + 'watches', {'watches': [bad]})
    page = request(200, 'POST', '/ui/debug/watch', {'session': state['session'], 'watches': 'item.where'}, form=True)
    assert 'data-unwatch="item.where"' in page and 'data-watch="item.where.label"' in page, page
    assert request(200, 'POST', path + 'inspect')['frames'][0]['line'] == 11
    request(200, 'POST', path + 'stop')


def test_compiler(compiler):
    def build(action, **changes):
        return request(200, 'POST', '/api/v1/builds', project(compiler=compiler, action=action, **changes))

    result = build('run', arguments=['a b', '$(id)'], input='Welt\n')
    assert result['program']['exitCode'] == 0, result
    assert result['program']['output'] == 'Hallo Welt\n["a b", "$(id)"]\n9\n', result
    test_performance(compiler)
    test_values(compiler)

    # Every template works, and so does a recipe in SDLang
    for template in ('console', 'layered'):
        created = request(200, 'POST', f'/api/v1/templates/{template}/projects', {'name': 'from-template'})
        for action in ('run', 'test'):
            result = request(200, 'POST', '/api/v1/builds', {**created, 'compiler': compiler, 'action': action})
            assert result['build']['exitCode'] == 0, result
            assert action == 'test' or result['program']['output'].startswith('Hallo UIM!'), result
    result = request(200, 'POST', '/api/v1/builds',
                     {'name': 'demo-sdl', 'files': test_recipes(), 'compiler': compiler, 'action': 'compile'})
    assert result['build']['exitCode'] == 0, result
    result = build('test')
    assert result['build']['exitCode'] == 0 and result['program'] is None, result
    result = build('compile', mode='release')
    assert result['build']['exitCode'] == 0, result
    result = build('run', files={'source/shapes/circle.d': CIRCLE.replace('return square', 'return missing')})
    assert result['program'] is None
    assert any(item['file'] == 'source/shapes/circle.d' and item['line'] == 11 and item['severity'] == 'error'
               for item in result['diagnostics']), result

    # The program sees neither the home directory nor the network, and it is stopped
    isolated = '''import std.file, std.socket, std.stdio;
void main() {
    writeln(exists("%s"));
    try { new TcpSocket(new InternetAddress("127.0.0.1", %d)); writeln("network"); }
    catch (Exception) writeln("offline");
    symlink("/etc/passwd", "source/link.d");
    stdout.flush();
    for (;;) {}
}''' % (root, port)
    result = build('run', files={'source/app.d': isolated})['program']
    assert result['isTimeout'] and result['output'] == 'false\noffline\n', result
    result = build('run', files={'source/app.d': 'import std.stdio; void main() { for (;;) writeln("spam"); }'})
    assert result['program']['isTruncated'], result['program']['exitCode']

    # Debugger
    start = project(compiler=compiler, arguments=['x y'], input='Welt\n', breakpoints=['source/shapes/circle.d:10'])
    state = request(201, 'POST', '/api/v1/debug', start)
    control = lambda command: request(200, 'POST', f'/api/v1/debug/{state["session"]}/{command}')
    assert state['status'] == 'paused' and 'Hallo Welt' in state['output'] and 'x y' in state['output'], state
    assert (state['frames'][0]['file'], state['frames'][0]['line']) == ('source/shapes/circle.d', 10), state
    assert state['frames'][1]['file'] == 'source/app.d'
    request(503, 'POST', '/api/v1/builds', project(compiler=compiler, action='compile'))
    state = control('next')
    assert {'name': 'square', 'value': '9'} in state['variables'], state
    state = control('finish')
    assert state['frames'][0]['file'] == 'source/app.d', state
    state = control('continue')
    assert state['status'] == 'finished' and state['output'].endswith('9\n'), state
    request(404, 'POST', f'/api/v1/debug/{state["session"]}/next')
    # Without breakpoints it pauses in main. A running program can be paused and stopped.
    state = request(201, 'POST', '/api/v1/debug', project(compiler=compiler, files={
        'source/app.d': 'module app;\nvoid main()\n{\n    int n;\n    for (;;) n++;\n}\n'}))
    assert state['status'] == 'paused' and state['frames'][0]['file'] == 'source/app.d', state
    assert control('continue')['status'] == 'running'
    assert control('pause')['status'] == 'paused'
    assert control('stop')['status'] == 'finished'
    request(422, 'POST', '/api/v1/debug', project(compiler=compiler, files={'source/app.d': 'void main() { x; }'}))


def test_configured_compiler():
    """A new compiler only needs an entry in the configuration."""
    request(201, 'POST', '/api/v1/languages', {'id': 'c', 'name': 'C', 'extensions': ['c']})
    code = '#include <stdio.h>\nint main(int argc, char **argv)\n{\n    int n = argc;\n    printf("%d", n);\n    return n;\n}\n'
    body = project(compiler='gcc', action='run', arguments=['a'], files={'main.c': code})
    result = request(200, 'POST', '/api/v1/builds', body)
    assert result['program']['output'] == '2' and result['program']['exitCode'] == 2, result
    request(400, 'POST', '/api/v1/builds', {**body, 'action': 'test'})
    request(400, 'POST', '/api/v1/profiles', {**body, 'kind': 'time'})
    state = request(201, 'POST', '/api/v1/debug', {**body, 'breakpoints': ['main.c:5']})
    assert state['frames'][0]['line'] == 5 and {'name': 'n', 'value': '2'} in state['variables'], state
    request(200, 'POST', f'/api/v1/debug/{state["session"]}/stop')
    request(200, 'DELETE', '/api/v1/languages/c')


with tempfile.TemporaryDirectory() as work:
    Path(work, 'dist').symlink_to(root / 'dist')
    settings = json.loads((root / 'config/default.json').read_text())
    settings['compilers'].append({'id': 'gcc', 'name': 'GCC', 'language': 'c', 'executable': 'gcc',
                                  'build': ['{executable}', '-g', '-o', '{output}', '{sources}']})
    Path(work, 'config').mkdir()
    Path(work, 'config/default.json').write_text(json.dumps(settings))
    server = subprocess.Popen([program], cwd=work,
                              env={**os.environ, 'STUDIO_PORT': str(port), 'STUDIO_RUN_TIMEOUT': '2'})
    try:
        for attempt in range(60):
            assert server.poll() is None
            try:
                test_guard()
                break
            except ConnectionRefusedError:
                time.sleep(.1)
        else:
            raise TimeoutError('server did not start')
        test_languages()
        test_snippets()
        test_templates()
        test_recipes()
        test_analysis()
        test_documentation()
        test_configured_compiler()
        available = {item['id']: item for item in request(200, 'GET', '/api/v1/compilers')}
        wanted = os.environ.get('STUDIO_TEST_COMPILERS')
        wanted = wanted.split(',') if wanted else [name for name, item in available.items() if item['isAvailable'] and name != 'gcc']
        assert wanted, available
        for name in wanted:
            assert available[name]['isAvailable'], available[name]
            test_compiler(name)
            print('ok', name, available[name]['details'])
        test_access(Path(work), wanted[0])
        test_folders(Path(work))
        # The server has to stop although a program is being debugged
        request(201, 'POST', '/api/v1/debug', project(compiler=wanted[0], input='x'))
        assert server.poll() is None
    finally:
        server.terminate()
        server.wait(timeout=5)
