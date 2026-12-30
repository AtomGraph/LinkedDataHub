#!/usr/bin/env python3
"""Subset the Material Symbols Rounded icon font to the icons LinkedDataHub uses.

The full variable font (src/main/fonts/material-symbols-rounded.woff2) holds ~4,300 icons over four axes
and weighs 5.4 MB. Browsers hold the window load event until it arrives, so it is subset here to:

  - the icons whose ligature names occur as words in the webapp's static sources (XSLT, JS, CSS, HTML),
    plus the names listed in src/main/fonts/extra-icons.txt (icons used only by packages and deployments);
  - the axis values the .msi rules in css/core.css use: wght 400, GRAD 0, opsz 24. FILL stays variable,
    as .msi (FILL 1) and .msi.outline (FILL 0) both use it.

Scanning for words is deliberately loose: a name in a map, a parameter default or a span all count, and a
common word that happens to be an icon name ("link", "check") only costs a few hundred bytes.

An icon name the subset lacks renders as its literal name, e.g. "smart_display". To use a new icon, add it
to the sources or to extra-icons.txt and rerun:

    python3 scripts/subset_icon_font.py

Requires fonttools and brotli (pip install fonttools brotli).
"""

import argparse
import io
import os
import re
import sys

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = os.path.join(ROOT, 'src/main/fonts/material-symbols-rounded.woff2')
EXTRA = os.path.join(ROOT, 'src/main/fonts/extra-icons.txt')
TARGET = os.path.join(ROOT, 'src/main/webapp/static/com/atomgraph/linkeddatahub/css/fonts/material-symbols-rounded.woff2')
SCAN = os.path.join(ROOT, 'src/main/webapp/static/com/atomgraph/linkeddatahub')
EXTENSIONS = ('.xsl', '.js', '.css', '.html', '.xhtml', '.rdf', '.xml', '.ttl')
# compiled or vendored files: their words are not icon names, and a SEF repeats the XSLT it was compiled from
SKIP = ('.sef.json', '.min.js', 'saxon-js', 'ol.js', 'yasqe', 'traqula')
AXES = {'wght': 400, 'GRAD': 0, 'opsz': 24}
WORD = re.compile(r'(?<![A-Za-z0-9_-])[a-z][a-z0-9_]*(?![A-Za-z0-9_-])')


def ligature_tables(font):
    """Yields every LigatureSubst subtable of the font's GSUB."""
    for lookup in font['GSUB'].table.LookupList.Lookup:
        for table in lookup.SubTable:
            if lookup.LookupType == 7:
                table = table.ExtSubTable
            if table.LookupType == 4:
                yield table


def ligature_names(font):
    """Maps each icon's ligature name to its glyph."""
    chars = {glyph: chr(code) for code, glyph in font.getBestCmap().items()}
    names = {}
    for table in ligature_tables(font):
        for first, ligatures in table.ligatures.items():
            for ligature in ligatures:
                components = [first] + ligature.Component
                if all(glyph in chars for glyph in components):
                    names[''.join(chars[glyph] for glyph in components)] = ligature.LigGlyph
    return names


def used_words(directory):
    words = set()
    for parent, _, files in os.walk(directory):
        for name in files:
            path = os.path.join(parent, name)
            if name.endswith(EXTENSIONS) and not any(skip in path for skip in SKIP):
                with open(path, encoding='utf-8', errors='ignore') as f:
                    words.update(WORD.findall(f.read()))
    return words


def extra_names(path):
    if not os.path.exists(path):
        return set()
    with open(path, encoding='utf-8') as f:
        return {line.split('#')[0].strip() for line in f} - {''}


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--source', default=SOURCE)
    parser.add_argument('--output', default=TARGET)
    parser.add_argument('--list', action='store_true', help='print the icon names kept')
    args = parser.parse_args()

    font = TTFont(args.source, recalcTimestamp=False)
    names = ligature_names(font)
    extras = extra_names(EXTRA)
    unknown = sorted(extras - names.keys())
    if unknown:
        sys.exit('not Material Symbols icons, in %s: %s' % (EXTRA, ', '.join(unknown)))
    keep = (used_words(SCAN) | extras) & names.keys()

    font = instancer.instantiateVariableFont(font, AXES)
    # reload the instance: the subsetter trips over the lazily loaded tables instancing leaves behind
    buffer = io.BytesIO()
    font.save(buffer)
    buffer.seek(0)
    font = TTFont(buffer, recalcTimestamp=False)

    # drop the ligatures of the icons not kept: the subsetter keeps every ligature whose components it keeps,
    # and the letters are the components of all of them
    dropped = {names[name] for name in names.keys() - keep} - {names[name] for name in keep}
    for table in ligature_tables(font):
        for first in list(table.ligatures):
            table.ligatures[first] = [ligature for ligature in table.ligatures[first] if ligature.LigGlyph not in dropped]
            if not table.ligatures[first]:
                del table.ligatures[first]

    options = subset.Options()
    options.flavor = 'woff2'
    options.layout_features = ['liga', 'rlig', 'rvrn']
    options.notdef_outline = True
    options.name_IDs = ['*']
    subsetter = subset.Subsetter(options)
    subsetter.populate(text=''.join(sorted(set(''.join(keep)))), glyphs=[names[name] for name in sorted(keep)])
    subsetter.subset(font)
    font.flavor = 'woff2'
    font.save(args.output)

    print('%d icons, %d bytes -> %s' % (len(keep), os.path.getsize(args.output), os.path.relpath(args.output, ROOT)))
    if args.list:
        print(' '.join(sorted(keep)))


if __name__ == '__main__':
    main()
