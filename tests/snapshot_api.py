"""Run against the locally built server with an isolated data directory."""
import http.client
import json
from pathlib import Path
import tempfile
import subprocess
import time

root = Path(__file__).resolve().parents[1]
api = '/api/v1/snapshots/'
headers = {'X-UIM-Studio': '1', 'Content-Type': 'application/json'}


def request(status, path=api, body=None, extra=headers):
    conn = http.client.HTTPConnection('127.0.0.1', 8787, timeout=4)
    try:
        conn.request('GET' if body is None else 'POST', path, body, extra)
        response = conn.getresponse()
        data = response.read()
        assert response.status == status, (path, response.status, data[:120])
        return data
    finally:
        conn.close()


with tempfile.TemporaryDirectory() as work:
    Path(work, 'dist').symlink_to(root / 'dist')
    server = subprocess.Popen([root / 'bin/uim-studio'], cwd=work)
    try:
        for attempt in range(60):
            assert server.poll() is None
            try:
                assert b'UIM Studio' in request(200, '/')
                break
            except ConnectionRefusedError:
                time.sleep(.1)
        else:
            raise TimeoutError('server did not start')
        request(403, extra={})
        request(403, extra={**headers, 'Origin': 'https://other.invalid'})
        request(403, extra={**headers, 'Host': 'other.invalid'})
        path = api + 'demo'
        request(404, path)
        request(400, path, '{}')
        request(400, path, '{"source/app.d":"","dub.json":"","../x":""}')
        files = {'source/app.d': 'void main(){}', 'dub.json': '{}'}
        request(201, path, json.dumps(files))
        request(409, path, json.dumps({**files, 'extra.d': ''}))
        assert json.loads(request(200, path)) == files
        assert json.loads(request(200)) == ['demo']
        request(404, '/data/snapshots/demo.json')
    finally:
        server.terminate()
        server.wait(timeout=5)
