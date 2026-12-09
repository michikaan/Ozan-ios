#!/usr/bin/env python3
"""Çevrimiçi hikaye kataloğunu hazırlar (GitHub Pages'in 'pages' dalı).

Kullanım: python3 scripts/publish_library.py <çıktı-klasörü>

Çıktı klasöründe:
  library.json            uygulamanın indirdiği katalog
  audio/<id>-<hash>.mp3   seslendirmeler (metin değişince yeni dosya; eskisi silinir)

Seslendirme anahtarı tanımlıysa (bkz. narrate.py) sesi olmayan hikayeler seslendirilir;
değilse hikaye sessiz yayınlanır ve uygulama onu iPhone'un sesiyle okur.
"""
import datetime
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from narrate import CODE, provider, render  # noqa: E402
from stories import load  # noqa: E402

out = pathlib.Path(sys.argv[1]).resolve()
audio_dir = out / "audio"
audio_dir.mkdir(parents=True, exist_ok=True)

old = {}
if (out / "library.json").exists():
    old = {s["id"]: s for s in json.loads((out / "library.json").read_text(encoding="utf-8")).get("stories", [])}

today = datetime.date.today().isoformat()
items, spent = [], 0
for s in load():
    prov = provider(s)
    mp3 = None
    if prov:
        mp3 = audio_dir / f"{s['id']}-{s['hash']}{CODE[prov]}.mp3"
        if not mp3.exists():
            print(f"> {s['title']} seslendiriliyor ({s['chars']} karakter, {prov})")
            try:
                mp3.write_bytes(render(s, prov))
                spent += s["chars"]
            except Exception as e:
                print(f"  ! {prov} başarısız ({e}); Edge sesine geçiliyor")
                prov = "edge"
                mp3 = audio_dir / f"{s['id']}-{s['hash']}{CODE[prov]}.mp3"
                if not mp3.exists():
                    mp3.write_bytes(render(s, prov))
    name = mp3.name if mp3 else ""
    # Aynı hikayenin eski sürüm seslerini temizle.
    for f in audio_dir.glob(f"{s['id']}-*.mp3"):
        if f.name != name:
            f.unlink()
    has = bool(mp3) and mp3.exists()
    items.append({
        "id": s["id"],
        "title": s["title"],
        "genre": s.get("genre", ""),
        "mood": s.get("mood", ""),
        "source": s.get("source", ""),
        "minutes": max(1, round(s["words"] / 105)),
        "audio": f"audio/{name}" if has else None,
        "voice": prov if has else None,
        "audioBytes": mp3.stat().st_size if has else 0,
        "added": old.get(s["id"], {}).get("added", today),
        "sections": s["sections"],
    })
    print(f"  {s['id']:34} {'ses var' if has else 'sessiz'}")

# Silinen hikayelerin sesleri
ids = {i["id"] for i in items}
for f in audio_dir.glob("*.mp3"):
    if f.name.rsplit("-", 1)[0] not in ids:
        f.unlink()

catalog = {"version": 1, "updated": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
           "stories": items}
(out / "library.json").write_text(json.dumps(catalog, ensure_ascii=False, indent=1), encoding="utf-8")
(out / ".nojekyll").write_text("")
print(f"{len(items)} hikaye yayında; bu sefer seslendirilen: {spent} karakter")
