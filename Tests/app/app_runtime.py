"""Runs the Debug app for behaviour the Core tests cannot reach. Links are recorded, never opened; saved settings are not changed."""
import json
import plistlib
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from urllib.parse import unquote, urlparse

app = Path(sys.argv[1]).resolve()
FIELDS = ['network', 'cpu', 'memory', 'disk', 'ipv4', 'ipv6', 'date', 'lunar']


def recorded(log, count):
    deadline = time.time() + 20
    while time.time() < deadline:
        lines = log.read_text().splitlines()
        if len(lines) >= count:
            break
        time.sleep(0.2)
    time.sleep(0.5)
    return log.read_text().splitlines()


def cold_launch(work, target, then=()):
    """Opens target with the app not running, then the other targets while it runs."""
    log = work / 'links.log'
    log.write_text('')
    try:
        subprocess.run(['open', '-n', '-g', '-a', str(app), target, '--args', '--record-links', str(log)], check=True)
        recorded(log, 1)
        for link in then:
            subprocess.run(['open', '-g', '-a', str(app), link], check=True)
        return recorded(log, 1 + len(then))
    finally:
        subprocess.run(['pkill', '-f', '--', f'--record-links {log}'])
        time.sleep(1)


def check_links(work):
    links = ['https://example.com/cold?a=1&b=2#part', 'https://example.com/warm']
    opened = cold_launch(work, links[0], links[1:])
    assert opened == links, f'link that launches the app, then one while it runs: {opened}'
    page = 'https://example.com/docs/page.html'
    opened = cold_launch(work, page)
    assert opened == [page], f'web link ending in .html: {opened}'
    for name in ['预览 page.html', '预览 page.xhtml']:
        file = work / name
        file.write_text('<html xmlns="http://www.w3.org/1999/xhtml"><head><title>p</title></head><body/></html>')
        urls = cold_launch(work, str(file))
        assert len(urls) == 1 and urls[0].startswith('file://'), urls
        assert Path(unquote(urlparse(urls[0]).path)).resolve() == file.resolve(), urls


def check_browser_declaration():
    """System Settings lists only apps that declare all of these as default browsers."""
    info = plistlib.loads((app / 'Contents/Info.plist').read_bytes())
    schemes = {scheme for entry in info['CFBundleURLTypes'] for scheme in entry['CFBundleURLSchemes']}
    types = {kind for entry in info['CFBundleDocumentTypes'] for kind in entry['LSItemContentTypes']}
    assert {'http', 'https'} <= schemes and {'public.html', 'public.xhtml'} <= types, f'{schemes} {types}'


def check_handoff(work):
    info = plistlib.loads((app / 'Contents/Info.plist').read_bytes())
    assert info.get('NSUserActivityTypes') == ['NSUserActivityTypeBrowsingWeb'], info.get('NSUserActivityTypes')
    log = work / 'handoff.log'
    log.write_text('')
    link = 'https://example.com/handoff?a=1'
    process = subprocess.Popen([str(app / 'Contents/MacOS/Nivlet'), '--record-links', str(log), '--handoff-link', link])
    try:
        assert recorded(log, 1) == [link], f'Handoff page: {log.read_text()}'
    finally:
        process.terminate()
        process.wait(10)


def check_network_speed():
    hidden = plistlib.dumps({field: field != 'network' for field in FIELDS}).decode()
    refresh = "send({action:'refreshSystemValues'})"
    report = "window.__replies.push({action:'network',message:document.getElementById('system-value-network').textContent})"
    result = subprocess.run([str(app / 'Contents/MacOS/Nivlet'), '-desktoptoolkit.system.v1', hidden, '--settings-smoke',
                             "showSection('systemSection')", refresh, '0', refresh, '0', report], capture_output=True, text=True, timeout=60)
    replies = json.loads(result.stdout.strip().splitlines()[-1])['replies']
    speed = [reply['message'] for reply in replies if reply['action'] == 'network']
    assert len(speed) == 1 and speed[0].count('B/s') == 2, f'network speed with the menu bar reading off: {speed}'


def check_clipboard_menu(work):
    history = work / 'clipboard-history'
    history.mkdir()
    result = subprocess.run([str(app / 'Contents/MacOS/Nivlet'), '--clipboard-menu-test', str(history)], capture_output=True, text=True, timeout=60)
    assert result.stdout.strip() == 'images 3 hidden 0', f'text icon, image thumbnail and image preview: {result.stdout} {result.stderr}'


def check_main_menu():
    result = subprocess.run([str(app / 'Contents/MacOS/Nivlet'), '--main-menu-test', '-AppleLanguages', '(en)'], capture_output=True, text=True, timeout=60)
    assert result.stdout.splitlines() == ['Nivlet|File|Edit|Window|Help', 'Reload Config|Open Config||Console...||Page Setup…|Print…'], result.stdout


failures = 0
with tempfile.TemporaryDirectory() as directory:
    for name, check in [('links reach the browser, including the one that launches the app', lambda: check_links(Path(directory))),
                        ('app declares what System Settings requires of a default browser', check_browser_declaration),
                        ('a page handed off from another device reaches the browser', lambda: check_handoff(Path(directory))),
                        ('settings page shows network speed while the menu bar reading is off', check_network_speed),
                        ('clipboard menu shows its icon, thumbnail and image preview', lambda: check_clipboard_menu(Path(directory))),
                        ('main menu has the File and Help menus', check_main_menu)]:
        try:
            check()
            print('PASS', name)
        except AssertionError as error:
            failures += 1
            print('FAIL', name, error)
sys.exit(1 if failures else 0)
