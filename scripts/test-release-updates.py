#!/usr/bin/env python3
"""Compile the production updater and test HTTP handling, progress and cancellation."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import subprocess
import plistlib
import shutil
import sys
import tempfile
import threading
import time


class DownloadFixture(BaseHTTPRequestHandler):
    def do_GET(self):
        data = b'O' * (512 * 1024)
        self.send_response(200)
        if self.path != '/unknown':
            self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        try:
            for offset in range(0, len(data), 16 * 1024):
                self.wfile.write(data[offset:offset + 16 * 1024])
                self.wfile.flush()
                time.sleep(0.025)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def log_message(self, format, *args):
        pass


root = Path(__file__).resolve().parent.parent
server = ThreadingHTTPServer(('127.0.0.1', 0), DownloadFixture)
thread = threading.Thread(target=server.serve_forever, daemon=True)
thread.start()
try:
    with tempfile.TemporaryDirectory(prefix="openairbattery-update-") as directory:
        binary = Path(directory) / "ReleaseUpdateTests"
        subprocess.run([
            "xcrun", "swiftc",
            str(root / "AirBattery/Supports/ReleaseUpdateChecker.swift"),
            str(root / "tests/ReleaseUpdateTests.swift"),
            "-o", str(binary),
        ], check=True)
        subprocess.run([
            str(binary), '--download-test-server', f'http://127.0.0.1:{server.server_port}',
            *sys.argv[1:],
        ], check=True)

        group_form = (root / 'AirBattery/Supports/GroupForm.swift').read_text()
        group_box = group_form[group_form.index('struct SGroupBox<'):group_form.index('\nstruct SItem<')]
        group_source = Path(directory) / 'GroupBox.swift'
        group_source.write_text('import SwiftUI\n' + group_box)
        contents = Path(directory) / 'UpdatePresentationTests.app/Contents'
        (contents / 'MacOS').mkdir(parents=True)
        with (contents / 'Info.plist').open('wb') as target:
            plistlib.dump({'CFBundleIdentifier': 'com.openairbattery.UpdatePresentationTests',
                          'CFBundleExecutable': 'UpdatePresentationTests',
                          'CFBundleDevelopmentRegion': 'en'}, target)
        for locale in ['en', 'zh-Hans', 'zh-Hant']:
            resources = contents / f'Resources/{locale}.lproj'
            resources.mkdir(parents=True)
            shutil.copyfile(root / f'AirBattery/{locale}.lproj/Localizable.strings',
                            resources / 'Localizable.strings')
        presentation_binary = contents / 'MacOS/UpdatePresentationTests'
        subprocess.run([
            'xcrun', 'swiftc',
            str(root / 'AirBattery/Supports/ReleaseUpdateChecker.swift'),
            str(root / 'AirBattery/ViewModel/UpdateSettingsView.swift'),
            str(group_source),
            str(root / 'tests/UpdatePresentationTests.swift'),
            '-o', str(presentation_binary),
        ], check=True)
        output = root / 'build/update-preview/snapshots'
        output.mkdir(parents=True, exist_ok=True)
        subprocess.run([str(presentation_binary), str(output), f'http://127.0.0.1:{server.server_port}'], check=True)
finally:
    server.shutdown()
    server.server_close()
    thread.join()
