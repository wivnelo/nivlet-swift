#!/usr/bin/env python3
import argparse
from pathlib import Path
import plistlib
import subprocess
import xml.etree.ElementTree as ET
import zipfile

ROOT = Path(__file__).resolve().parent.parent
SPARKLE = 'http://www.andymatuschak.org/xml-namespaces/sparkle'
FEED = 'https://wivnelo.github.io/Nivlet/appcast.xml'
PUBLIC_KEY = 'BZOLe5gdPobi3DhB5l13XFopkGgkPP/V6I/kzY3YXKg='


def archive_info(archive):
    with zipfile.ZipFile(archive) as package:
        info = plistlib.loads(package.read('Nivlet.app/Contents/Info.plist'))
    if info['CFBundleIdentifier'] != 'dev.local.DesktopToolkit':
        raise SystemExit('Unexpected bundle identifier')
    if info['SUFeedURL'] != FEED or info['SUPublicEDKey'] != PUBLIC_KEY:
        raise SystemExit('Unexpected update feed or public key')
    expected = f'Nivlet-{info["CFBundleShortVersionString"]}-build{info["CFBundleVersion"]}-arm64.zip'
    if archive.name != expected:
        raise SystemExit(f'Expected {expected}')
    return info['CFBundleShortVersionString'], info['CFBundleVersion']


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('archive', type=Path)
    parser.add_argument('--notes', type=Path, required=True)
    parser.add_argument('--download-url', required=True)
    parser.add_argument('--release-url', required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    version, build = archive_info(args.archive)
    tool = ROOT / 'vendor/sparkle-2.10.0/bin/sign_update'
    command = [str(tool), '--account', 'dev.local.DesktopToolkit.updates']
    signature = subprocess.check_output(command + ['-p', str(args.archive)], text=True).strip()
    subprocess.run(command + ['--verify', str(args.archive), signature], check=True)
    ET.register_namespace('sparkle', SPARKLE)
    rss = ET.Element('rss', version='2.0')
    channel = ET.SubElement(rss, 'channel')
    ET.SubElement(channel, 'title').text = 'Nivlet for Mac Updates'
    ET.SubElement(channel, 'link').text = 'https://wivnelo.github.io/Nivlet/'
    item = ET.SubElement(channel, 'item')
    ET.SubElement(item, 'title').text = f'Nivlet {version} · Build {build}'
    ET.SubElement(item, f'{{{SPARKLE}}}version').text = build
    ET.SubElement(item, f'{{{SPARKLE}}}shortVersionString').text = version
    ET.SubElement(item, f'{{{SPARKLE}}}minimumSystemVersion').text = '13.0'
    ET.SubElement(item, f'{{{SPARKLE}}}hardwareRequirements').text = 'arm64'
    ET.SubElement(item, 'link').text = args.release_url
    ET.SubElement(item, 'description').text = ' '.join(args.notes.read_text(encoding='utf-8').split())
    ET.SubElement(item, 'enclosure', {
        'url': args.download_url,
        'length': str(args.archive.stat().st_size),
        'type': 'application/octet-stream',
        f'{{{SPARKLE}}}edSignature': signature,
    })
    ET.indent(rss)
    ET.ElementTree(rss).write(args.output, encoding='utf-8', xml_declaration=True)
    print(f'Signed feed for {version} Build {build}: {args.output}')


if __name__ == '__main__':
    main()
