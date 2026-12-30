"""The part of the REST interface of GitHub that the studio uses, with one repository in memory."""
import base64
import hashlib
import io
import json
import re
import threading
import zipfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlsplit

TOKEN = 'ghp_0123456789abcdef'


def blob_id(data):
    return hashlib.sha1(b'blob %d\0' % len(data) + data).hexdigest()


class Repository:
    def __init__(self):
        self.is_read_only = False  # Like a token without the permission to write
        self.blobs, self.trees, self.commits, self.branches, self.requests, self.archives = {}, {}, {}, {}, [], []
        self.push('main', {'dub.sdl': b'name "tool"\ntargetType "executable"\n',
                           'source/app.d': b'module app;\r\nvoid main() {}\r\n', 'run.sh': b'#!/bin/sh\n',
                           'logo.png': b'\x89PNG\0', '.github/ci.yml': b'on: push\n', 'version.txt': b'$Format$\n'})

    def add_tree(self, files):
        for data in files.values():
            self.blobs[blob_id(data)] = data
        tree = hashlib.sha1(repr(sorted(files.items())).encode()).hexdigest()
        self.trees[tree] = dict(files)
        return tree

    def add_commit(self, tree, parents, message=''):
        commit = hashlib.sha1(f'{tree}{parents}{message}{len(self.commits)}'.encode()).hexdigest()
        self.commits[commit] = {'tree': tree, 'parents': parents, 'message': message}
        return commit

    def push(self, branch, files):
        self.branches[branch] = self.add_commit(self.add_tree(files), [])

    def files(self, branch='main'):
        return self.trees[self.commits[self.branches[branch]]['tree']]


def serve(port=0, context=None):
    """Returns the server, whose attribute `repository` can be changed."""
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *arguments):
            pass

        def answer(self, status, value, kind='application/json', **headers):
            data = value if isinstance(value, bytes) else json.dumps(value).encode()
            self.send_response(status)
            for name, text in headers.items():
                self.send_header(name, text)
            self.send_header('Content-Type', kind)
            self.send_header('Content-Length', str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def handle_request(self):
            repository = self.server.repository
            if self.command == 'POST' and repository.is_read_only:
                self.rfile.read(int(self.headers.get('Content-Length') or 0))
                return self.answer(403, {'message': 'Resource not accessible by personal access token'})
            path = unquote(urlsplit(self.path).path)
            length = int(self.headers.get('Content-Length') or 0)
            body = json.loads(self.rfile.read(length)) if length else None
            token = (self.headers.get('Authorization') or '').removeprefix('Bearer ')
            repository.requests.append((self.command, path, token))
            if token and token != TOKEN:
                return self.answer(401, {'message': 'Bad credentials'})
            described = {'full_name': 'octo/tool', 'default_branch': 'main', 'description': None, 'private': False,
                         'permissions': {'push': bool(token)}}
            if path == '/user':
                return self.answer(200, {'login': 'octocat'}) if token else self.answer(401, {'message': 'Requires authentication'})
            if path == '/user/repos':
                return self.answer(200, [described])
            match = re.fullmatch(r'/repos/octo/tool(/.*)?', path)
            if not match:
                return self.answer(404, {'message': 'Not Found'})
            rest = match[1] or ''
            if self.command == 'GET':
                if not rest:
                    return self.answer(200, described)
                if rest == '/branches':
                    return self.answer(200, [{'name': name} for name in repository.branches])
                kind, _, name = rest[1:].partition('/')
                if kind == 'branches' and name in repository.branches:
                    commit = repository.branches[name]
                    return self.answer(200, {'commit': {'sha': commit, 'commit': {'tree': {'sha': repository.commits[commit]['tree']}}}})
                if rest.startswith('/git/trees/'):
                    files = repository.trees[rest.rsplit('/', 1)[1]]
                    entries = [{'path': file, 'type': 'blob', 'mode': '100755' if file == 'run.sh' else '100644',
                                'sha': blob_id(data), 'size': len(data)} for file, data in files.items()]
                    entries += [{'path': 'source', 'type': 'tree', 'mode': '040000', 'sha': '1' * 40},
                                {'path': 'link', 'type': 'blob', 'mode': '120000', 'sha': '2' * 40, 'size': 3}]
                    return self.answer(200, {'truncated': False, 'tree': entries})
                if rest.startswith('/git/blobs/'):
                    data = repository.blobs[rest.rsplit('/', 1)[1]]
                    return self.answer(200, {'content': base64.encodebytes(data).decode(), 'encoding': 'base64'})
                if rest.startswith('/zipball/'):
                    return self.answer(302, b'', Location=f'{self.server.archive}/archive/{name}')
            if self.command == 'POST' and rest == '/git/trees':
                files = dict(repository.trees[body['base_tree']])
                for item in body['tree']:
                    assert item['mode'] == ('100755' if item['path'] == 'run.sh' else '100644'), item
                    if item.get('sha', '') is None:
                        del files[item['path']]
                    else:
                        files[item['path']] = item['content'].encode()
                return self.answer(201, {'sha': repository.add_tree(files)})
            if self.command == 'POST' and rest == '/git/commits':
                return self.answer(201, {'sha': repository.add_commit(body['tree'], body['parents'], body['message'])})
            if self.command == 'POST' and rest == '/git/refs':
                name = body['ref'].removeprefix('refs/heads/')
                if name in repository.branches:
                    return self.answer(422, {'message': 'Reference already exists'})
                repository.branches[name] = body['sha']
                return self.answer(201, {})
            if self.command == 'PATCH' and rest.startswith('/git/refs/heads/'):
                name = rest.removeprefix('/git/refs/heads/')
                assert body['force'] is False
                if repository.commits[body['sha']]['parents'] != [repository.branches[name]]:
                    return self.answer(422, {'message': 'Update is not a fast forward'})
                repository.branches[name] = body['sha']
                return self.answer(200, {})
            return self.answer(404, {'message': 'Not Found'})

        def do_GET(self):
            if self.path.startswith('/archive/'):
                self.server.repository.archives.append(self.headers.get('Authorization'))
                files = self.server.repository.trees[self.server.repository.commits[self.path.rsplit('/', 1)[1]]['tree']]
                buffer = io.BytesIO()
                with zipfile.ZipFile(buffer, 'w', zipfile.ZIP_DEFLATED) as archive:
                    archive.writestr('octo-tool-1/', '')
                    for file, data in files.items():
                        # Like `export-subst` of Git
                        archive.writestr('octo-tool-1/' + file, b'changed' if file == 'version.txt' else data)
                return self.answer(200, buffer.getvalue(), 'application/zip')
            self.handle_request()

        do_POST = do_PATCH = handle_request

    server = ThreadingHTTPServer(('127.0.0.1', port), Handler)
    if context:
        server.socket = context.wrap_socket(server.socket, server_side=True)
    server.repository = Repository()
    server.address = f'http{"s" if context else ""}://127.0.0.1:{server.server_port}'
    # Another host than the interface, like codeload.github.com. The studio only accepts that with HTTPS.
    server.archive = f'https://localhost:{server.server_port}' if context else server.address
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


if __name__ == '__main__':
    import sys
    import time
    serve(int(sys.argv[1]))
    time.sleep(3600)
