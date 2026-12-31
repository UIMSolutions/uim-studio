"""Tests accounts, tenants, shared projects and repositories of the built server.

Needs openssl. GitHub is replaced by fake_github.py. STUDIO_TEST_PROGRAM is the server to test.
"""
import http.client
import json
import os
from pathlib import Path
import socket
import ssl
import subprocess
import tempfile
import time
from urllib.parse import urlencode

import fake_github

root = Path(__file__).resolve().parents[1]
program = os.environ.get('STUDIO_TEST_PROGRAM', root / 'bin/uim-studio')
PASSWORD = 'correct-horse'
FILES = {'dub.json': '{"name":"demo","targetType":"executable"}', 'source/app.d': 'module app;\nvoid main() {}\n'}


class Client:
    """A browser with its cookie."""

    def __init__(self, port, cookie=''):
        self.port, self.cookie = port, cookie

    def raw(self, method, path, body=None, headers=None):
        connection = http.client.HTTPConnection('127.0.0.1', self.port, timeout=30)
        try:
            connection.request(method, path, body, {'Cookie': self.cookie, 'X-UIM-Studio': '1', **(headers or {})})
            response = connection.getresponse()
            return response.status, response.read().decode(), response
        finally:
            connection.close()

    def call(self, status, method, path, body=None):
        got, data, _ = self.raw(method, '/api/v1/' + path, None if body is None else json.dumps(body),
                                {'Content-Type': 'application/json'})
        assert got == status, (method, path, got, data[:500])
        return json.loads(data) if data else None

    def ui(self, status, path, **form):
        got, data, _ = self.raw('POST', '/ui/' + path, urlencode(form, True), {'Content-Type': 'application/x-www-form-urlencoded'})
        assert got == status, (path, got, data[:500])
        return data

    def login(self, tenant, user, password=PASSWORD, status=303, **headers):
        got, data, response = self.raw('POST', '/login', urlencode({'tenant': tenant, 'user': user, 'password': password}),
                                       {'Content-Type': 'application/x-www-form-urlencoded', **headers})
        assert got == status, (got, data[:500])
        if status == 303:
            cookie = response.getheader('Set-Cookie')
            assert 'HttpOnly' in cookie and 'SameSite=Strict' in cookie, cookie
            self.cookie = cookie.split(';')[0]
        return self


class Studio:
    def __init__(self, work, **settings):
        with socket.socket() as probe:
            probe.bind(('127.0.0.1', 0))
            self.port = probe.getsockname()[1]
        env = {**os.environ, 'STUDIO_PORT': str(self.port), 'STUDIO_LOG_LEVEL': 'error',
               **{'STUDIO_' + key.upper(): value for key, value in settings.items()}}
        self.process = subprocess.Popen([program], cwd=work, env=env)

    def __enter__(self):
        for attempt in range(100):
            assert self.process.poll() is None, 'server did not start'
            try:
                self.client().raw('GET', '/')
                return self
            except ConnectionRefusedError:
                time.sleep(.1)
        raise TimeoutError

    def __exit__(self, *_):
        self.process.terminate()
        self.process.wait(timeout=5)

    def client(self):
        return Client(self.port)


def test_login(studio):
    guest = studio.client()
    status, _, response = guest.raw('GET', '/')
    assert status == 302 and response.getheader('Location').endswith('/login')
    assert 'name="password"' in guest.raw('GET', '/login')[1]
    for path in ('profile', 'projects', 'users', 'compilers', 'snapshots/', 'sandbox'):
        guest.call(401, 'GET', path)
    guest.ui(401, 'profile')
    guest.login('default', 'admin', 'wrong', 401)
    guest.login('default', 'nobody', PASSWORD, 401)
    guest.login('../default', 'admin', PASSWORD, 401)
    guest.login('default', 'admin', PASSWORD, 403, Origin='https://evil.example')
    operator = studio.client().login('default', 'admin')
    page = operator.raw('GET', '/')[1]
    assert 'data-user="default/admin"' in page and 'data-admin' in page
    assert operator.call(200, 'GET', 'profile') == {'tenant': 'default', 'user': 'admin', 'name': 'Administrator',
                                                    'role': 'operator', 'github': None}
    # Guessing gets slower, also with the right password
    for _ in range(5):
        studio.client().login('default', 'victim', 'wrong', 401)
    page = studio.client().raw('POST', '/login', 'tenant=default&user=victim&password=x',
                               {'Content-Type': 'application/x-www-form-urlencoded'})[1]
    assert 'Fehlversuche' in page, page
    other = studio.client().login('default', 'admin')
    other.call(200, 'POST', 'session/logout')
    other.call(401, 'GET', 'profile')
    return operator


def test_accounts(studio, operator):
    operator.call(201, 'POST', 'tenants', {'id': 'acme', 'name': 'Acme <1>', 'admin': 'ada', 'password': PASSWORD})
    operator.call(409, 'POST', 'tenants', {'id': 'acme', 'name': 'Acme', 'admin': 'ada', 'password': PASSWORD})
    operator.call(201, 'POST', 'tenants', {'id': 'other', 'name': 'Other', 'admin': 'ada', 'password': PASSWORD})
    ada = studio.client().login('acme', 'ada')
    for user in ('bob', 'eve', 'tom'):
        ada.call(201, 'POST', 'users', {'id': user, 'name': user.title(), 'password': PASSWORD})
    ada.call(409, 'POST', 'users', {'id': 'bob', 'name': 'Bob', 'password': PASSWORD})
    ada.call(400, 'POST', 'users', {'id': 'zoe', 'name': 'Zoe', 'password': 'short'})
    ada.call(403, 'POST', 'users', {'id': 'zoe', 'name': 'Zoe', 'password': PASSWORD, 'role': 'operator'})
    ada.call(201, 'POST', 'groups', {'id': 'team', 'name': 'Team', 'members': ['bob']})
    # Neither other tenants nor the hashes are visible
    assert [item['id'] for item in ada.call(200, 'GET', 'tenants')] == ['acme']
    assert 'scrypt' not in str(ada.call(200, 'GET', 'users'))
    ada.call(403, 'GET', 'users?tenant=other')
    ada.call(403, 'POST', 'tenants', {'id': 'x', 'name': 'X', 'admin': 'x', 'password': PASSWORD})
    ada.call(403, 'PUT', 'tenants/other', {'name': 'X'})
    bob = studio.client().login('acme', 'bob')
    for path in ('users', 'groups?tenant=other', 'users?tenant=other'):
        bob.call(403, 'GET', path)
    bob.call(403, 'POST', 'users', {'id': 'zoe', 'name': 'Zoe', 'password': PASSWORD})
    bob.call(403, 'PUT', 'users/bob', {'name': 'Bob', 'role': 'admin'})
    bob.ui(403, 'administration')
    page = operator.ui(200, 'administration', tenant='acme')
    assert 'Acme &lt;1&gt;' in page and 'value="bob"' in page, page
    # Browsers treat every value of these attributes as true
    assert 'checked="false"' not in page and 'selected="false"' not in page, page
    assert page.count('checked="checked"') == 1, page
    ada.ui(200, 'administration/group', id='team', name='Team', members=['bob', 'tom'])
    assert ada.call(200, 'GET', 'groups')[0]['members'] == ['bob', 'tom']
    # A new password ends all sessions
    tom = studio.client().login('acme', 'tom')
    tom.call(400, 'PUT', 'profile/password', {'current': 'wrong', 'password': 'another-password'})
    tom.call(200, 'PUT', 'profile/password', {'current': PASSWORD, 'password': 'another-password'})
    tom.call(401, 'GET', 'profile')
    tom.login('acme', 'tom', PASSWORD, 401)
    tom.login('acme', 'tom', 'another-password')
    ada.call(200, 'PUT', 'users/tom', {'name': 'Tom', 'isDisabled': True})
    tom.call(401, 'GET', 'profile')
    ada.call(409, 'DELETE', 'users/ada')
    return ada, bob


def test_isolation(studio, ada, bob):
    """Catalogs belong to the tenant, snapshots and builds to the user."""
    stranger = studio.client().login('other', 'ada')
    ada.call(201, 'POST', 'snippets', {'id': 'mine', 'name': 'Mine', 'prefix': 'mine', 'text': 'x'})
    assert any(item['id'] == 'mine' for item in bob.call(200, 'GET', 'snippets'))
    assert not any(item['id'] == 'mine' for item in stranger.call(200, 'GET', 'snippets'))
    status, _, _ = ada.raw('POST', '/api/v1/snapshots/secret', json.dumps(FILES), {'Content-Type': 'application/json'})
    assert status == 201
    assert ada.call(200, 'GET', 'snapshots/') == ['secret'] and bob.call(200, 'GET', 'snapshots/') == []
    bob.call(404, 'GET', 'snapshots/secret')
    stranger.call(404, 'GET', 'snapshots/secret')
    # Folders of the server are never reachable
    ada.call(503, 'POST', 'folders/read', {'path': str(root)})


def test_projects(studio, ada, bob):
    eve, stranger = studio.client().login('acme', 'eve'), studio.client().login('other', 'ada')
    project = eve.call(201, 'POST', 'projects', {'name': 'demo', 'files': FILES})
    path = 'projects/' + project['id']
    assert project['right'] == 'manage' and project['files'] == FILES and bob.call(200, 'GET', 'projects') == []
    for client in (bob, stranger):
        client.call(404, 'GET', path)
        client.call(404, 'GET', path + '/state')
        client.call(404, 'POST', path + '/write', {'changes': []})
        client.call(404, 'PUT', path + '/members', {'members': []})
        client.call(404, 'DELETE', path)
    # A group may read, then write
    member = {'id': 'team', 'isGroup': True, 'right': 'read'}
    eve.call(200, 'PUT', path + '/members', {'members': [member]})
    [found] = bob.call(200, 'GET', 'projects')
    assert found['right'] == 'read' and 'files' not in found, found
    read = bob.call(200, 'GET', path)
    change = {'file': 'source/app.d', 'content': '// bob\n', 'version': read['versions']['source/app.d']}
    bob.call(403, 'POST', path + '/write', {'changes': [change]})
    bob.call(403, 'PUT', path + '/members', {'members': []})
    assert 'Team' in eve.ui(200, 'sharing/add', shared=project['id'], member='group:team', right='write')
    bob.call(200, 'POST', path + '/write', {'changes': [change]})
    state = eve.call(200, 'GET', path + '/state')
    assert state['revision'] == 2 and state['editor'] == 'bob', state
    times = eve.call(200, 'GET', path)['times']
    assert set(times) == set(FILES) and all(abs(value / 1000 - time.time()) < 60 for value in times.values()), times
    error = eve.call(409, 'POST', path + '/write', {'changes': [{**change, 'content': '// eve\n'}]})
    assert 'bob' in error['error'], error
    eve.call(200, 'POST', path + '/write', {'changes': [{**change, 'content': '// eve\n'}], 'force': True})
    eve.call(400, 'POST', path + '/write', {'changes': [{'file': '../x', 'content': 'x'}]})
    # Leaving the group ends the access at once
    ada.call(200, 'PUT', 'groups/team', {'name': 'Team', 'members': []})
    bob.call(404, 'GET', path)
    eve.call(200, 'PUT', path + '/members', {'members': [{'id': 'bob', 'right': 'write'}]})
    bob.call(200, 'GET', path)
    # Projects of removed users go to the admin, and a new user with the same name gets nothing
    ada.call(200, 'DELETE', 'users/eve')
    eve.call(401, 'GET', 'profile')
    assert ada.call(200, 'GET', path)['owner'] == 'ada'
    ada.call(201, 'POST', 'users', {'id': 'eve', 'name': 'Eve', 'password': PASSWORD})
    eve.login('acme', 'eve').call(404, 'GET', path)
    ada.call(200, 'DELETE', path)
    bob.call(404, 'GET', path)


def test_github(client, github, work):
    repository = github.repository
    where = {'repository': 'https://github.com/octo/tool'}
    # Without a token, public repositories can be read
    content = client.call(200, 'POST', 'github/read', where)
    assert content['repository'] == 'octo/tool' and content['branch'] == 'main' and content['name'] == 'tool', content
    assert sorted(content['files']) == ['dub.sdl', 'run.sh', 'source/app.d', 'version.txt'], content
    assert content['files']['version.txt'] == '$Format$\n' and content['skipped'] == ['link', 'logo.png'], content
    assert not content['canWrite']
    client.call(404, 'POST', 'github/read', {'repository': 'octo/missing'})
    client.call(404, 'POST', 'github/read', {**where, 'branch': 'missing'})
    client.call(400, 'POST', 'github/read', {'repository': '../user'})
    change = {'file': 'source/app.d', 'content': 'module app;\nint a;\n', 'version': content['versions']['source/app.d']}
    commit = {**where, 'branch': 'main', 'message': 'Änderung', 'changes': [change]}
    assert 'Token' in client.call(400, 'POST', 'github/commit', commit)['error']

    client.call(400, 'PUT', 'profile/github', {'token': 'ghp_wrong_token'})
    assert client.call(200, 'PUT', 'profile/github', {'token': fake_github.TOKEN})['github'] == 'octocat'
    stored = [file for file in Path(work).rglob('*') if file.is_file()]
    assert any(file.name == 'github.json' for file in stored)
    assert not any(fake_github.TOKEN.encode() in file.read_bytes() for file in stored)
    assert fake_github.TOKEN not in client.ui(200, 'profile')
    assert client.call(200, 'GET', 'github/repositories')[0]['repository'] == 'octo/tool'
    assert client.call(200, 'POST', 'github/branches', where) == ['main']

    # The message says how to repair a token without the permission to write
    repository.is_read_only = True
    assert 'Read and write' in client.call(403, 'POST', 'github/commit', commit)['error']
    repository.is_read_only = False

    # Line endings, permissions and other files stay
    result = client.call(200, 'POST', 'github/commit', {**commit, 'changes': [
        change, {'file': 'new.d', 'content': 'x\n', 'version': ''},
        {'file': 'version.txt', 'version': content['versions']['version.txt']},
        {'file': 'run.sh', 'content': '#!/bin/bash\n', 'version': content['versions']['run.sh']}]})
    files = repository.files()
    assert files['source/app.d'] == b'module app;\r\nint a;\r\n' and files['new.d'] == b'x\n', files
    assert 'version.txt' not in files and '.github/ci.yml' in files and 'logo.png' in files, files
    assert repository.commits[repository.branches['main']]['message'] == 'Änderung'
    current = client.call(200, 'POST', 'github/read', {**where, 'branch': 'main'})
    assert current['commit'] == result['commit'] and all(current['versions'][k] == v for k, v in result['versions'].items())
    count = len(repository.requests)
    same = client.call(200, 'POST', 'github/read', {**where, 'branch': 'main', 'known': result['commit']})
    assert 'files' not in same and len(repository.requests) == count + 1, same

    # Changes of others are only replaced on request
    repository.push('main', {**files, 'source/app.d': b'// other\n'})
    change = {'file': 'source/app.d', 'content': '// mine\n', 'version': result['versions']['source/app.d']}
    assert 'source/app.d' in client.call(409, 'POST', 'github/commit', {**commit, 'changes': [change]})['error']
    assert repository.files()['source/app.d'] == b'// other\n'
    client.call(200, 'POST', 'github/commit', {**commit, 'changes': [change], 'force': True, 'target': 'feature/x'})
    assert repository.files('feature/x')['source/app.d'] == b'// mine\n'
    assert repository.files()['source/app.d'] == b'// other\n'
    client.call(409, 'POST', 'github/commit', {**commit, 'changes': [change], 'force': True, 'target': 'feature/x'})
    client.call(400, 'POST', 'github/commit', {**commit, 'changes': [{'file': 'link', 'content': 'x'}], 'force': True})
    client.call(400, 'POST', 'github/commit', {**commit, 'message': ' '})
    client.call(200, 'DELETE', 'profile/github')
    assert client.call(200, 'GET', 'profile')['github'] is None


def test_certificates(work):
    """A server with a certificate that nobody trusts must not get a token."""
    key, certificate = Path(work, 'key.pem'), Path(work, 'certificate.pem')
    subprocess.run(['openssl', 'req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '2', '-subj', '/CN=127.0.0.1',
                    '-addext', 'subjectAltName=IP:127.0.0.1,IP:127.0.0.2,DNS:127.0.0.1,DNS:127.0.0.2,DNS:localhost', '-keyout', key, '-out', certificate],
                   check=True, stderr=subprocess.DEVNULL)
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(certificate, key)
    github = fake_github.serve(context=context)
    # Use a distinct HTTPS host without relying on localhost address-family ordering.
    archives = fake_github.serve(context=context, host='127.0.0.2')
    archives.repository = github.repository
    github.archive = archives.address
    for trusted, status in ((None, 503), (str(certificate), 200)):
        settings = {'github_certificates': trusted} if trusted else {}
        with Studio(work, github_api=github.address, token='secret-secret-secret', **settings) as studio:
            client = studio.client()
            got, data, _ = client.raw('PUT', '/api/v1/profile/github', json.dumps({'token': fake_github.TOKEN}),
                                      {'Content-Type': 'application/json', 'Authorization': 'Bearer secret-secret-secret'})
            assert got == status, (trusted, got, data)
            assert bool(github.repository.requests) == (status == 200)
            if status == 200:
                # The archive comes from another host, which must not get the token
                got, data, _ = client.raw('POST', '/api/v1/github/read', '{"repository":"octo/tool"}',
                                          {'Content-Type': 'application/json', 'Authorization': 'Bearer secret-secret-secret'})
                assert got == 200 and json.loads(data)['canWrite'], data
                assert github.repository.archives == [None], github.repository.archives


with tempfile.TemporaryDirectory() as work:
    Path(work, 'dist').symlink_to(root / 'dist')
    github = fake_github.serve()
    with Studio(work, accounts='true', admin_password=PASSWORD, github_api=github.address) as studio:
        operator = test_login(studio)
        ada, bob = test_accounts(studio, operator)
        test_isolation(studio, ada, bob)
        test_projects(studio, ada, bob)
        test_github(ada, github, work)
        assert bob.call(200, 'GET', 'profile')['github'] is None
        operator.call(200, 'PUT', 'tenants/acme', {'name': 'Acme', 'isDisabled': True})
        ada.call(401, 'GET', 'profile')
        ada.login('acme', 'ada', PASSWORD, 401)
        operator.call(409, 'PUT', 'tenants/default', {'name': 'X', 'isDisabled': True})
    print('ok accounts')
with tempfile.TemporaryDirectory() as work:
    Path(work, 'dist').symlink_to(root / 'dist')
    github = fake_github.serve()
    with Studio(work, github_api=github.address) as studio:
        # Without protection, everybody on this computer could use the token
        client = studio.client()
        client.call(403, 'PUT', 'profile/github', {'token': fake_github.TOKEN})
        client.call(200, 'POST', 'github/read', {'repository': 'octo/tool'})
        client.call(404, 'GET', 'users')
    print('ok github')


def test_public(work):
    host = 'studio.example.org'
    headers = {'Host': host, 'Origin': 'https://' + host}
    form = {**headers, 'Content-Type': 'application/x-www-form-urlencoded'}
    password = 'public-test-password'
    body = urlencode(dict(tenant='default', user='admin', password=password))
    with Studio(work, accounts='true', public_url=headers['Origin'], admin_password=password) as studio:
        browser = studio.client()
        assert browser.raw('GET', '/login')[0] == 403
        assert browser.raw('POST', '/login', body, {**form, 'Origin': ''})[0] == 403
        assert browser.raw('GET', '/api/v1/profile', headers=headers)[0] == 401
        assert browser.raw('POST', '/api/v1/session/logout', headers=headers)[0] == 401
        status, _, response = browser.raw('POST', '/login', body, form)
        assert status == 303, status
        cookie = response.getheader('Set-Cookie')
        assert cookie.startswith('__Host-') and 'Secure' in cookie and 'HttpOnly' in cookie
        assert 'SameSite=Strict' in cookie and 'Domain=' not in cookie
        browser.cookie = cookie.split(';')[0]
        status, _, response = browser.raw('GET', '/api/v1/profile', headers=headers)
        assert status == 200 and response.getheader('Cache-Control') == 'no-store'
        assert response.getheader('Strict-Transport-Security') == 'max-age=31536000'
        for change in ({'Origin': 'null'}, {'Origin': 'https://other.example.org'},
                       {'Sec-Fetch-Site': 'same-site'}, {'X-UIM-Studio': '0'}):
            assert browser.raw('POST', '/api/v1/session/logout', headers={**headers, **change})[0] == 403
        assert browser.raw('POST', '/ui/profile', headers={'Host': host})[0] == 403
        assert browser.raw('POST', '/api/v1/session/logout', headers=headers)[0] == 200
        assert browser.raw('GET', '/api/v1/profile', headers=headers)[0] == 401
    with Studio(work, accounts='true', public_url=headers['Origin']) as studio:
        assert studio.client().raw('GET', '/login', headers=headers)[0] == 200


with tempfile.TemporaryDirectory() as work:
    Path(work, 'dist').symlink_to(root / 'dist')
    test_public(work)
    print('ok public server')

with tempfile.TemporaryDirectory() as work:
    Path(work, 'dist').symlink_to(root / 'dist')
    test_certificates(work)
    print('ok github certificates')
