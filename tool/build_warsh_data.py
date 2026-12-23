#!/usr/bin/env python3
"""Bundle the publisher's Warsh text and font, and build the verse map.

The Quran text is copied byte for byte. Nothing here edits or normalises it.

Inputs, downloaded by hand (see assets/data/warsh/SOURCE.md):
  1. UthmanicWarsh_v2-1.zip from the King Fahd Complex
  2. data/ayah-map.json of github.com/quran-ws/quran-text at commit c5b9936a
  3. a Hafs text file of the King Fahd Complex (JSON rows), for the check only

  python3 -I tool/build_warsh_data.py <zip> <ayah-map.json> <hafs.json>

The map says which Warsh verses hold the words of each Hafs verse. It is taken
from (2) and compared here with an alignment of the letters of (1) and (3).
The script stops when the two disagree.
"""
import difflib
import hashlib
import io
import json
import re
import sys
import unicodedata
import zipfile
from pathlib import Path

ZIP_SHA256 = "d847a7e7002dfbed5d28db6684fd1d9c3d50b8bb63ad64cb38a46b9dad788b47"
OUT = Path(__file__).resolve().parent.parent / "assets"


def letters(text):
    """Consonants only, for the comparison. Never written anywhere."""
    text = re.sub("[\ufc00-\ufdff]", "", text)
    text = "".join(
        c for c in unicodedata.normalize("NFD", text)
        if unicodedata.category(c) == "Lo"
    )
    return re.sub("[\u0621\u0627\u0671\u0649\u064a\u0648\u06d2\u0640]", "", text)


def rows_by_sura(rows, sura, aya, text):
    out = {}
    for row in rows:
        out.setdefault(int(row[sura]), []).append((int(row[aya]), row[text]))
    return out


def align(hafs, warsh):
    """{hafs ayah: set of warsh ayahs} from matching runs of letters."""
    def flat(verses):
        chars, owner = [], []
        for number, text in verses:
            for c in letters(text):
                chars.append(c)
                owner.append(number)
        return "".join(chars), owner

    h, h_owner = flat(hafs)
    w, w_owner = flat(warsh)
    counts = {}
    for a, b, size in difflib.SequenceMatcher(None, h, w, False).get_matching_blocks():
        for i in range(size):
            key = (h_owner[a + i], w_owner[b + i])
            counts[key] = counts.get(key, 0) + 1
    result = {}
    for (ha, wa), n in counts.items():
        # One or two stray letters at a boundary are alignment noise.
        size = min(h_owner.count(ha), w_owner.count(wa))
        if n >= 3 or n * 2 >= size:
            result.setdefault(ha, set()).add(wa)
    return result


def main():
    zip_path, map_path, hafs_path = sys.argv[1:4]
    blob = Path(zip_path).read_bytes()
    if hashlib.sha256(blob).hexdigest() != ZIP_SHA256:
        sys.exit("the zip is not the publisher's version 2.1")
    archive = zipfile.ZipFile(io.BytesIO(blob))

    def member(suffix):
        name = next(n for n in archive.namelist() if n.endswith(suffix))
        return archive.read(name)

    text = member("warshData_v2-1.txt")
    font = member("uthmanic_warsh_v21.ttf")
    lines = text.decode("utf-8-sig").splitlines()
    head = lines[0].split("\t")
    rows = [dict(zip(head, line.split("\t"))) for line in lines[1:] if line]
    warsh = rows_by_sura(rows, "sura_no", "aya_no", "aya_text")

    # Hafs verses, each with the first and last Warsh verse that holds its words.
    ranges = {}
    for entry in json.loads(Path(map_path).read_text("utf-8"))["ayahs"]:
        w = entry["warsh"]
        ranges.setdefault(entry["surah"], []).append(
            [w["ayah"], w.get("ayah_last", w["ayah"])]
        )

    hafs_rows = json.loads(Path(hafs_path).read_text("utf-8-sig"))
    keys = hafs_rows[0]
    sura_key = "sura_no" if "sura_no" in keys else "sora"
    hafs = rows_by_sura(hafs_rows, sura_key, "aya_no", "aya_text")

    different = []
    for sura in range(1, 115):
        found = align(hafs[sura], warsh[sura])
        for number, (first, last) in enumerate(ranges[sura], 1):
            if first == 0:
                continue  # The basmala of Al-Fatihah has no number in Warsh.
            if found.get(number) != set(range(first, last + 1)):
                different.append((sura, number, (first, last), found.get(number)))
        covered = {a for r in ranges[sura] for a in range(r[0], r[1] + 1)} - {0}
        if covered != {n for n, _ in warsh[sura]}:
            sys.exit(f"sura {sura}: the map does not cover every Warsh verse")
    print(f"{len(rows)} Warsh verses, {sum(map(len, ranges.values()))} Hafs verses")
    if different:
        for item in different:
            print("DIFFERENT", *item)
        sys.exit(1)

    (OUT / "data/warsh/warshData_v2-1.txt").write_bytes(text)
    (OUT / "fonts/uthmanic_warsh_v21.ttf").write_bytes(font)
    (OUT / "data/warsh/hafs_to_warsh.json").write_text(
        json.dumps([ranges[s] for s in range(1, 115)], separators=(",", ":")) + "\n"
    )
    print("text", hashlib.sha256(text).hexdigest())
    print("font", hashlib.sha256(font).hexdigest())


main()
