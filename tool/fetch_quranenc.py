#!/usr/bin/env python3
"""Download a text from QuranEnc.com, unchanged, for the app bundle.

QuranEnc allows republishing when the text is not modified, the publisher and
QuranEnc.com are credited, the version is shown and new versions are followed.
See docs/decisions/2026-12-22-offline-content-sources.md.

  python3 -I tool/fetch_quranenc.py ar arabic_moyassar 1.0.1
  python3 -I tool/fetch_quranenc.py en english_rwwad 1.0.22

It writes the text, downloads it a second time and compares the file with it
verse by verse. `--check` only does the comparison.
"""
import json
import re
import sys
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

API = "https://quranenc.com/api/v1"
OUT = Path(__file__).resolve().parent.parent / "assets/data/translations"


def get(path):
    request = urllib.request.Request(API + path, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.load(response)


def download(key):
    """The texts and the notes by verse, exactly as QuranEnc sends them."""
    texts, notes = {}, {}
    with ThreadPoolExecutor(6) as pool:
        surahs = list(pool.map(lambda s: get(f"/translation/sura/{key}/{s}"), range(1, 115)))
    for surah in surahs:
        for row in surah["result"]:
            verse = f"{row['sura']}:{row['aya']}"
            texts[verse] = row["translation"]
            if row["footnotes"]:
                notes[verse] = row["footnotes"]
    return texts, notes


args = [a for a in sys.argv[1:] if a != "--check"]
if len(args) != 3:
    sys.exit(__doc__)
language, key, version = args
live = get(f"/translations/updates?key={key}")["version"]
if live != version:
    sys.exit(f"QuranEnc now has version {live}. Fetch that one and update the file name and the credit.")

name = key.split("_", 1)[1]
target = OUT / f"{language}_{name}_quranenc_{version}.json"
if "--check" not in sys.argv:
    texts, notes = download(key)
    # A text without notes is a plain map from verse to text.
    content = {"texts": texts, "notes": notes} if notes else texts
    target.write_text(json.dumps(content, ensure_ascii=False, separators=(",", ":")) + "\n", "utf-8")

stored = json.loads(target.read_text("utf-8"))
texts, notes = (stored["texts"], stored["notes"]) if "texts" in stored else (stored, {})
source_texts, source_notes = download(key)
if len(texts) != 6236 or not all(t.strip() for t in texts.values()):
    sys.exit("a verse is missing")
different = [
    v for v in source_texts.keys() | texts.keys() | notes.keys()
    if texts.get(v) != source_texts.get(v) or notes.get(v) != source_notes.get(v)
]
if different:
    sys.exit(f"{len(different)} verses differ from the source: {sorted(different)[:10]}")
number = re.compile(r"\[\d+\]")
loose = [v for v in texts if number.findall(texts[v]) != number.findall(notes.get(v, ""))]
if loose:
    sys.exit(f"{len(loose)} verses have a number without its note: {loose[:10]}")
print(f"{target.name}: {len(texts)} verses, {len(notes)} with notes, all equal to the source, {target.stat().st_size} bytes")
