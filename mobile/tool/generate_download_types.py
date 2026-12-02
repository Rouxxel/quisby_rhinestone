"""Regenerates the downloadExtensions table in lib/features/payload_result/url_facts.dart
from the extension -> MIME type list in data/mime_types.json.

    python tool/generate_download_types.py    (run from mobile/)

Layering:
  - CURATED entries win outright: security-critical phrasing and endings the
    MIME list does not cover at all (msi, dmg, iso, scripts, ...).
  - Everything else derives its human kind from the MIME type, either through
    the explicit KIND_BY_MIME table or the major-type fallback (video, audio,
    image).
  - Web-native types (html, css, js, json, xml, feeds, plain text, fonts) are
    EXCLUDED: a link to them is a web resource, not a download, and reporting
    it would be noise.
"""

import json
import re
import os

HERE = os.path.dirname(os.path.abspath(__file__))

# Authoritative entries: security phrasing plus endings the MIME list lacks.
CURATED = {
    'apk': 'an Android app package',
    'exe': 'a Windows program',
    'msi': 'a Windows installer',
    'dmg': 'a macOS disk image',
    'pkg': 'a macOS installer package',
    'iso': 'a disk image',
    'jar': 'a Java archive',
    'bat': 'a Windows batch script',
    'ps1': 'a PowerShell script',
    'scr': 'a Windows screensaver (program)',
}

# Endings that are web resources rather than downloads — noise if reported.
EXCLUDED = {
    'htm', 'html', 'xhtml', 'css', 'js', 'mjs', 'ts', 'map', 'json',
    'xml', 'atom', 'rss', 'toml', 'yaml', 'yml', 'txt', 'log', 'md',
    'eot', 'otf', 'ttf', 'woff', 'woff2', 'ico',
}

KIND_BY_MIME = {
    'application/vnd.debian.binary-package': 'a Debian Linux package',
    'application/x-rpm': 'an RPM Linux package',
    'application/octet-stream': 'a binary file',
    'application/wasm': 'a WebAssembly module',
    'application/x-7z-compressed': 'a 7z archive',
    'application/zip': 'a Zip archive',
    'application/vnd.rar': 'a RAR archive',
    'application/x-tar': 'a tar archive',
    'application/gzip': 'a gzip-compressed file',
    'application/x-bzip2': 'a bzip2-compressed file',
    'application/x-xz': 'an xz-compressed file',
    'application/zstd': 'a zstd-compressed file',
    'application/pdf': 'a PDF document',
    'application/msword': 'a Word document',
    'application/vnd.ms-powerpoint': 'a PowerPoint presentation',
    'application/vnd.ms-powerpoint.presentation.macroenabled.12': 'a macro-enabled PowerPoint presentation',
    'application/vnd.ms-excel': 'an Excel spreadsheet',
    'application/vnd.ms-excel.sheet.macroenabled.12': 'a macro-enabled Excel spreadsheet',
    'application/vnd.oasis.opendocument.text': 'an OpenDocument text document',
    'application/vnd.oasis.opendocument.presentation': 'an OpenDocument presentation',
    'application/vnd.oasis.opendocument.spreadsheet': 'an OpenDocument spreadsheet',
    'application/rtf': 'a rich-text document',
    'application/x-tex': 'a TeX document',
    'text/csv': 'a CSV data file',
    'image/vnd.adobe.photoshop': 'a Photoshop document',
}

KIND_BY_MAJOR = {
    'video': 'a video file',
    'audio': 'an audio file',
    'image': 'an image file',
}

OFFICE_XML = {
    'wordprocessingml': 'a Word document',
    'presentationml': 'a PowerPoint presentation',
    'spreadsheetml': 'an Excel spreadsheet',
}


def kind_for(mime):
    if mime in KIND_BY_MIME:
        return KIND_BY_MIME[mime]
    if 'openxmlformats-officedocument' in mime:
        for fragment, kind in OFFICE_XML.items():
            if fragment in mime:
                return kind
    major = mime.split('/')[0]
    return KIND_BY_MAJOR.get(major)


def main():
    with open(os.path.join(HERE, '..', '..', 'data', 'mime_types.json'), encoding='utf-8') as f:
        mime_types = json.load(f)

    table = {}
    for ext, mime in mime_types.items():
        ext = ext.lstrip('.').lower()
        if ext in EXCLUDED:
            continue
        kind = kind_for(mime)
        if kind is not None:
            table[ext] = kind
    table.update(CURATED)

    lines = ['const Map<String, String> downloadExtensions = {']
    for ext in sorted(table):
        escaped = table[ext].replace("'", "\'")
        lines.append(f"  '{ext}': '{escaped}',")
    lines.append('};')
    dart_table = '\n'.join(lines)

    target = os.path.join(HERE, '..', 'lib', 'features', 'payload_result', 'url_facts.dart')
    with open(target, encoding='utf-8') as f:
        src = f.read()
    pattern = re.compile(r'const Map<String, String> downloadExtensions = \{.*?\};', re.DOTALL)
    assert pattern.search(src), 'downloadExtensions table not found'
    src = pattern.sub(lambda _: dart_table, src, count=1)
    with open(target, 'w', encoding='utf-8', newline='\n') as f:
        f.write(src)
    print(f'wrote {len(table)} entries')


if __name__ == '__main__':
    main()
