"""Regenerates the ccTLD -> country table in lib/features/payload_result/url_facts.dart
from the ISO 3166 country-code list in this directory.

    python tool/generate_country_codes.py    (run from mobile/)

country_codes.json is the classic ISO 3166-1 alpha-2 snapshot. It is stale
(circa 2009: Swaziland, Libyan Arab Jamahiriya, Netherlands Antilles), so this
generator applies a small, documented corrections layer:

  - WITHDRAWN codes removed entirely (the territories dissolved; the endings
    are retired or never saw use): an (Netherlands Antilles, 2010),
    cs (Serbia and Montenegro, 2006).
  - MODERN codes the snapshot predates: bq, cw, me, rs, ss, sx.
  - NON-ISO endings that exist in the DNS root anyway: uk (the real United
    Kingdom ending; ISO's gb is unused) and ac (Ascension Island).
  - NAME OVERRIDES: natural modern English names, including the leading
    article where the sentence "the country code for X" needs one.

Any ISO entry without an override keeps the snapshot's name.
"""

import json
import re
import os

HERE = os.path.dirname(os.path.abspath(__file__))

WITHDRAWN = {'an', 'cs'}

MODERN_ADDITIONS = {
    'bq': 'the Caribbean Netherlands',
    'cw': 'Curaçao',
    'me': 'Montenegro',
    'rs': 'Serbia',
    'ss': 'South Sudan',
    'sx': 'Sint Maarten',
}

NON_ISO_ENDINGS = {
    'uk': 'the United Kingdom',
    'ac': 'Ascension Island',
}

# Natural modern names. Entries starting with "the" read correctly inside the
# sentence "the country code for X".
NAME_OVERRIDES = {
    'ae': 'the United Arab Emirates',
    'ax': 'Åland',
    'bn': 'Brunei',
    'bo': 'Bolivia',
    'bs': 'the Bahamas',
    'cc': 'the Cocos Islands',
    'cd': 'the Democratic Republic of the Congo',
    'cf': 'the Central African Republic',
    'cg': 'the Republic of the Congo',
    'ci': 'Ivory Coast',
    'ck': 'the Cook Islands',
    'cz': 'Czechia',
    'do': 'the Dominican Republic',
    'fk': 'the Falkland Islands',
    'fm': 'Micronesia',
    'fo': 'the Faroe Islands',
    'gb': 'the United Kingdom',
    'im': 'the Isle of Man',
    'io': 'the British Indian Ocean Territory',
    'ir': 'Iran',
    'km': 'the Comoros',
    'kp': 'North Korea',
    'kr': 'South Korea',
    'ky': 'the Cayman Islands',
    'la': 'Laos',
    'ly': 'Libya',
    'md': 'Moldova',
    'mh': 'the Marshall Islands',
    'mk': 'North Macedonia',
    'mo': 'Macau',
    'mp': 'the Northern Mariana Islands',
    'mv': 'the Maldives',
    'nl': 'the Netherlands',
    'ph': 'the Philippines',
    'pn': 'the Pitcairn Islands',
    'ps': 'Palestine',
    're': 'Réunion',
    'ru': 'Russia',
    'sb': 'the Solomon Islands',
    'sc': 'the Seychelles',
    'st': 'São Tomé and Príncipe',
    'sy': 'Syria',
    'sz': 'Eswatini',
    'tc': 'the Turks and Caicos Islands',
    'tw': 'Taiwan',
    'tz': 'Tanzania',
    'us': 'the United States',
    'va': 'the Vatican',
    'vg': 'the British Virgin Islands',
    'vi': 'the U.S. Virgin Islands',
    'vn': 'Vietnam',
}


def main():
    with open(os.path.join(HERE, '..', '..', 'data', 'country_codes.json'), encoding='utf-8') as f:
        iso = json.load(f)

    table = {}
    for name, code in iso.items():
        code = code.lower()
        if code in WITHDRAWN:
            continue
        table[code] = NAME_OVERRIDES.get(code, name)
    table.update(MODERN_ADDITIONS)
    table.update(NON_ISO_ENDINGS)

    lines = ['const Map<String, String> ccTldCountries = {']
    for code in sorted(table):
        escaped = table[code].replace("'", "\'")
        lines.append(f"  '{code}': '{escaped}',")
    lines.append('};')
    dart_table = '\n'.join(lines)

    target = os.path.join(HERE, '..', 'lib', 'features', 'payload_result', 'url_facts.dart')
    with open(target, encoding='utf-8') as f:
        src = f.read()
    pattern = re.compile(r'const Map<String, String> ccTldCountries = \{.*?\};', re.DOTALL)
    assert pattern.search(src), 'table not found in url_facts.dart'
    src = pattern.sub(lambda _: dart_table, src, count=1)
    with open(target, 'w', encoding='utf-8', newline='\n') as f:
        f.write(src)
    print(f'wrote {len(table)} entries')


if __name__ == '__main__':
    main()
