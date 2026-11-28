#!/usr/bin/env python3
"""Print only CJN crash type/termination and symbolic frames from CI reports."""
import json
import pathlib
import re


def safe(value):
    return re.sub(r'[a-zA-Z][a-zA-Z0-9+.-]*://\S+', '[redacted URI]', str(value))[:300]


def main():
    reports = pathlib.Path.home() / 'Library/Logs/DiagnosticReports'
    paths = sorted(reports.glob('cjn_iptv*.ips'), key=lambda p: p.stat().st_mtime)[-3:]
    decoder = json.JSONDecoder()
    for path in paths:
        if path.stat().st_size > 5 * 1024 * 1024:
            print('CJN crash report exceeds diagnostic summary limit.')
            continue
        try:
            text = path.read_text(encoding='utf-8')
            _, end = decoder.raw_decode(text)
            report = json.loads(text[end:].strip())
            print('CJN native crash summary:')
            for section in ('exception', 'termination'):
                value = report.get(section, {})
                print(section, {k: safe(v) for k, v in value.items()
                    if k in ('type', 'signal', 'codes', 'namespace', 'code', 'indicator')})
            images = report.get('usedImages', [])
            index = report.get('faultingThread', 0)
            threads = report.get('threads', [])
            if isinstance(index, int) and index < len(threads):
                for frame in threads[index].get('frames', [])[:20]:
                    image_index = frame.get('imageIndex', -1)
                    image = images[image_index].get('name', '?') if 0 <= image_index < len(images) else '?'
                    print(safe(image), safe(frame.get('symbol', '[no symbol]')))
        except (ValueError, KeyError, TypeError, OSError):
            print('CJN crash report could not be summarized.')
    if not paths:
        print('No CJN .ips crash reports were available.')


if __name__ == '__main__':
    main()
