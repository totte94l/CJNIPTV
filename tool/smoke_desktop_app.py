#!/usr/bin/env python3
"""Launch the exact packaged app; Windows also verifies portable Release dependencies."""
import argparse
import json
import os
import pathlib
import plistlib
import queue
import shutil
import subprocess
import tempfile
import threading
import time
import uuid
from verify_windows_bundle import verify_bundle, process_modules, verify_runtime_locations


def valid_report(report, token):
    return (report.get('token') == token and report.get('status') == 'ready'
            and report.get('channels', 0) > 0
            and report.get('volume') == 80
            and report.get('width', 0) >= 600 and report.get('height', 0) >= 400
            and report.get('colors', 0) >= 16
            and report.get('nonBlackRatio', 0) > .1)


def finish_probe(process, reader, captures):
    """Close our app before removing files its Windows writer may still hold."""
    if process.poll() is None:
        process.terminate()
        try:
            process.wait(timeout=10)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()
    reader.join(timeout=2)
    for path in captures:
        for attempt in range(5):
            try:
                path.unlink(missing_ok=True)
                break
            except PermissionError:
                if attempt == 4:
                    # Cleanup must not invalidate an already verified first screen.
                    # A virus scanner may briefly retain a handle after app exit.
                    print('Temporary startup capture cleanup was deferred.')
                else:
                    time.sleep(.05)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('target', choices=['macos', 'windows'])
    parser.add_argument('application', type=pathlib.Path)
    parser.add_argument('--output', type=pathlib.Path, required=True)
    parser.add_argument('--timeout', type=float, default=60)
    args = parser.parse_args()
    source = args.application.resolve(strict=True)
    args.output.mkdir(parents=True, exist_ok=True)
    token = uuid.uuid4().hex
    with tempfile.TemporaryDirectory(prefix='cjn-packaged-start-') as temporary:
        directory = pathlib.Path(temporary)
        if args.target == 'macos':
            if source.is_dir():
                bundle = directory / source.name
                shutil.copytree(source, bundle, symlinks=True)
            else:
                # Input is the app archive created by this repository's CI.
                subprocess.run(['tar', '-xzf', str(source), '-C', str(directory)], check=True)
                bundles = list(directory.glob('*.app'))
                if len(bundles) != 1:
                    raise SystemExit('Expected one application bundle in the generated archive.')
                bundle = bundles[0]
            info = plistlib.loads((bundle / 'Contents/Info.plist').read_bytes())
            executable = bundle / 'Contents/MacOS' / info['CFBundleExecutable']
        else:
            windows_package = verify_bundle(source.parent)
            runner = directory / 'runner'
            shutil.copytree(source.parent, runner)
            executable = runner / source.name
        reports = queue.Queue()
        process = subprocess.Popen(
            [str(executable)], cwd=str(executable.parent),
            env={**os.environ, 'CJN_STARTUP_SMOKE': token},
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            text=True, encoding='utf-8', errors='replace',
        )

        def read_reports():
            for line in process.stdout:
                marker = 'CJN_STARTUP_SMOKE '
                if marker not in line:
                    continue  # Never echo raw native diagnostics or URLs.
                try:
                    value = json.loads(line.split(marker, 1)[1])
                    if value.get('token') == token:
                        reports.put(value)
                except (ValueError, AttributeError):
                    pass

        reader = threading.Thread(target=read_reports, daemon=True)
        reader.start()
        captures = []
        try:
            deadline = time.monotonic() + args.timeout
            while time.monotonic() < deadline:
                try:
                    report = reports.get(timeout=.25)
                    break
                except queue.Empty:
                    report_file = pathlib.Path(tempfile.gettempdir()) / f'cjn-startup-{token}.json'
                    try:
                        value = json.loads(report_file.read_text())
                        if value.get('token') == token:
                            report = value
                            break
                    except (OSError, ValueError, AttributeError):
                        pass
                    if process.poll() is not None:
                        raise SystemExit('Packaged app exited before a populated first screen.')
            else:
                raise SystemExit('Packaged app did not reach a populated first screen within the startup deadline.')
            if not valid_report(report, token):
                raise SystemExit('Packaged app startup or non-black UI verification failed.')
            # The explicitly enabled app probe refuses capture unless demo mode is active.
            image = pathlib.Path(report['image'])
            if image.name != f'cjn-startup-{token}.png':
                raise SystemExit('Unexpected startup capture filename.')
            captures = [image, image.with_suffix('.json')]
            shutil.copyfile(image, args.output / f'{args.target}-startup.png')
            evidence = {key: report[key] for key in (
                'status', 'channels', 'volume', 'width', 'height', 'colors', 'nonBlackRatio')}
            if args.target == 'windows':
                evidence['runtimeModules'] = verify_runtime_locations(process_modules(process.pid), executable.parent)
                (args.output / 'windows-package.json').write_text(json.dumps(windows_package, indent=2), encoding='utf-8')
                print('Windows loader used the application-local Release C++ runtime.')
            (args.output / f'{args.target}-startup.json').write_text(json.dumps(evidence, indent=2))
            print('Packaged app launched directly: populated, non-black demo screen and initialized volume verified.')
            print(json.dumps(evidence))
        finally:
            finish_probe(process, reader, captures)



if __name__ == '__main__':
    main()
