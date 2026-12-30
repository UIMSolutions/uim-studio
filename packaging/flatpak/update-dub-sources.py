"""Writes dub-sources.json, because Flatpak builds have no network.

Run this after every change of dub.selections.json. Downloads each package once to get its checksum.
"""
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
from urllib.parse import quote
from urllib.request import Request, urlopen

here = Path(__file__).resolve().parent
versions = json.loads((here / '../../dub.selections.json').read_text())['versions']


def source(item):
    name, version = item
    url = f'https://code.dlang.org/packages/{name}/{quote(version)}.zip'
    with urlopen(Request(url, headers={'User-Agent': 'dub-sources'}), timeout=120) as response:
        digest = hashlib.sha256(response.read()).hexdigest()
    return {'type': 'archive', 'archive-type': 'zip', 'url': url, 'sha256': digest, 'dest': f'dub/{name}/{version}'}


with ThreadPoolExecutor(6) as pool:
    sources = list(pool.map(source, sorted(versions.items())))
(here / 'dub-sources.json').write_text(json.dumps(sources, indent=4) + '\n')
print(len(sources), 'packages')
