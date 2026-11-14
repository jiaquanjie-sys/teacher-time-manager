"""Verify the public signed update and executable downloads without storing downloads."""
import base64
import hashlib
import json
import pathlib
import sys
import urllib.request

root = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(root / 'server/.deploy-deps'))
from cryptography.hazmat.primitives.serialization import load_pem_public_key

base = 'https://api.teacherdesk.top'
expected_version = sys.argv[1] if len(sys.argv) > 1 else '0.2.37'
expected_build = int(sys.argv[2]) if len(sys.argv) > 2 else 38
expected_force = '--force-install' in sys.argv
with urllib.request.urlopen(base + '/v1/updates/latest', timeout=60) as response:
    latest = json.load(response)
payload = base64.b64decode(latest['release']['payload'])
key = load_pem_public_key((root / 'server/src/update-public-key.pem').read_bytes())
key.verify(base64.b64decode(latest['release']['signature']), payload)
manifest = json.loads(payload)
assert (manifest['version'], manifest['build']) == (expected_version, expected_build)
assert latest['forceInstall'] is expected_force and latest['minimumSyncVersion'] is None
verified = []
for item in manifest['files']:
    local = root / 'app_flutter/build/windows/x64/runner/Release' / item['path']
    assert local.stat().st_size == item['size']
    assert hashlib.sha256(local.read_bytes()).hexdigest() == item['sha256']
    if item['path'] not in ['teacher_time_manager.exe', 'ttm_updater.exe', 'data/app.so']:
        continue
    digest, length = hashlib.sha256(), 0
    with urllib.request.urlopen(base + '/v1/updates/files/' + item['sha256'], timeout=60) as response:
        while True:
            chunk = response.read(1024 * 1024)
            if not chunk:
                break
            digest.update(chunk)
            length += len(chunk)
    assert length == item['size'] and digest.hexdigest() == item['sha256']
    verified.append(item['path'])
updater = next(item for item in manifest['files'] if item['path'] == 'ttm_updater.exe')
request = urllib.request.Request(base + '/v1/updates/files/' + updater['sha256'], headers={'Range': 'bytes=1-'})
with urllib.request.urlopen(request, timeout=60) as response:
    assert response.status == 206 and response.headers['Content-Range'].startswith('bytes 1-')
summary = {'version': manifest['version'], 'build': manifest['build'], 'signatureVerified': True,
           'localFilesMatchSignedManifest': len(manifest['files']), 'publicDownloadsVerified': verified,
           'rangeResumeVerified': True, 'forceInstall': latest['forceInstall'], 'minimumSyncVersion': None}
(root / f'packaging/phase2-production-verification/update-download-verification-{expected_build}.json').write_text(json.dumps(summary, indent=2))
print(json.dumps(summary))
