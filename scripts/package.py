#!/usr/bin/env python3
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parent.parent
TEAM = '3Z4GD8C2JP'


def run(*command, **options):
    print('+', *command, flush=True)
    return subprocess.run([str(part) for part in command], check=True, **options)


def notarize(path, profile, record, staple=None):
    result = run('xcrun', 'notarytool', 'submit', path, '--keychain-profile', profile,
                 '--wait', '--output-format', 'json', capture_output=True, text=True)
    record.write_text(result.stdout)
    status = json.loads(result.stdout)
    if status.get('status') != 'Accepted':
        raise SystemExit(f'Notarization of {path.name} was {status.get("status")}, submission {status.get("id")}')
    run('xcrun', 'stapler', 'staple', staple or path)
    run('xcrun', 'stapler', 'validate', staple or path)


def make_dmg(app, dmg, volume):
    dmgbuild = Path(os.environ.get('NIVLET_DMGBUILD') or ROOT / 'build/dmg-venv/bin/dmgbuild')
    run(dmgbuild, '-s', ROOT / 'Resources/dmg/dmg-settings.py', '-D', f'app={app}',
        '-D', f'background={ROOT / "Resources/dmg/background.tiff"}', volume, dmg, stdout=subprocess.DEVNULL)
    with tempfile.TemporaryDirectory(prefix='nivlet-dmg-') as mount:
        run('hdiutil', 'attach', '-nobrowse', '-readonly', '-noautoopen', '-mountpoint', mount, dmg,
            stdout=subprocess.DEVNULL)
        try:
            for name in ('.DS_Store', '.background.tiff', app.name):
                if not (Path(mount) / name).exists():
                    raise SystemExit(f'DMG is missing {name}')
            if os.readlink(Path(mount) / 'Applications') != '/Applications':
                raise SystemExit('DMG Applications link does not point to /Applications')
            run('codesign', '--verify', '--deep', '--strict', Path(mount) / app.name)
        finally:
            run('hdiutil', 'detach', mount, '-quiet')


def sha256(path):
    digest = hashlib.sha256()
    with path.open('rb') as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b''):
            digest.update(chunk)
    return digest.hexdigest()


def main():
    identity, profile = os.environ['NIVLET_SIGN_IDENTITY'], os.environ['NIVLET_NOTARY_PROFILE']
    build = os.environ['NIVLET_BUILD_NUMBER']
    version = (ROOT / 'VERSION').read_text().strip()
    base = f'Nivlet-{version}-build{build}-arm64'
    dist = ROOT / 'build/dist'
    archive, dmg, checksums = dist / f'{base}.zip', dist / f'{base}.dmg', dist / f'{base}.sha256'
    for path in (archive, dmg, checksums):
        if path.exists():
            raise SystemExit(f'Refusing overwrite: {path}')
    dist.mkdir(parents=True, exist_ok=True)
    app = Path(run('sh', ROOT / 'scripts/build.sh', 'Release', capture_output=True, text=True).stdout.strip().splitlines()[-1])
    run('sh', ROOT / 'scripts/sign.sh', app, identity)
    details = run('codesign', '-dv', '--verbose=4', app, capture_output=True, text=True).stderr
    if f'TeamIdentifier={TEAM}' not in details.splitlines():
        raise SystemExit('Release app is not signed by the Nivlet team')
    with tempfile.TemporaryDirectory(prefix='nivlet-notary-') as work:
        submission = Path(work) / f'{base}-notary.zip'
        run('ditto', '-c', '-k', '--sequesterRsrc', '--keepParent', app, submission)
        notarize(submission, profile, dist / f'{base}-notary-app.json', staple=app)
    run('spctl', '-a', '-vvv', '-t', 'exec', app)
    run('ditto', '-c', '-k', '--sequesterRsrc', '--keepParent', app, archive)
    run(sys.executable, '-I', ROOT / 'scripts/check-privacy.py', '--zip', archive)
    make_dmg(app, dmg, f'Nivlet {version}')
    run('codesign', '--force', '--sign', identity, '--timestamp', dmg)
    notarize(dmg, profile, dist / f'{base}-notary-dmg.json')
    run('spctl', '-a', '-vvv', '-t', 'open', '--context', 'context:primary-signature', dmg)
    checksums.write_text(''.join(f'{sha256(path)}  {path.name}\n' for path in (archive, dmg)))
    print(f'Release ready: {archive.name} {archive.stat().st_size} bytes, {dmg.name} {dmg.stat().st_size} bytes')


if __name__ == '__main__':
    main()
