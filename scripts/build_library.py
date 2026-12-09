#!/usr/bin/env python3
"""Stories/*.md + Audio/*.mp3 -> Resources/library.json (uygulamanın okuduğu katalog)."""
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from stories import ROOT, load  # noqa: E402

AUDIO = ROOT / "Audio"
items = []
for s in load():
    audio = AUDIO / f"{s['id']}.mp3"
    stamp = AUDIO / f"{s['id']}.hash"
    has_audio = audio.exists() and stamp.exists() and stamp.read_text().strip() == s["hash"]
    items.append({
        "id": s["id"],
        "title": s["title"],
        "genre": s.get("genre", ""),
        "mood": s.get("mood", ""),
        "source": s.get("source", ""),
        "minutes": max(1, round(s["words"] / 105)),
        "audio": f"{s['id']}.mp3" if has_audio else None,
        "sections": s["sections"],
    })
    print(f"{s['id']:32} {'ses var' if has_audio else 'ses YOK (cihaz sesi kullanılacak)'}")

out = ROOT / "Resources" / "library.json"
out.parent.mkdir(exist_ok=True)
out.write_text(json.dumps({"stories": items}, ensure_ascii=False, indent=1), encoding="utf-8")
print(f"{len(items)} hikaye -> {out.relative_to(ROOT)}")
