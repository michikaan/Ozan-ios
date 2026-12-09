#!/usr/bin/env python3
"""Hikayeleri yapay zeka sesiyle seslendirir: Audio/<id>.mp3 (+ <id>.hash).

Yalnızca sesi olmayan ya da metni değişen hikayeler seslendirilir; böylece kota boşa gitmez.
Sağlayıcı ortam değişkenlerinden seçilir (Codemagic'te gizli değişken olarak tanımlanır):

  Edge:       anahtar gerekmez (pip install edge-tts + ffmpeg); isteğe bağlı EDGE_VOICE, EDGE_RATE, EDGE_PITCH
  Azure:      AZURE_SPEECH_KEY, AZURE_SPEECH_REGION   (isteğe bağlı: AZURE_VOICE, varsayılan tr-TR-EmelNeural)
  ElevenLabs: ELEVENLABS_API_KEY                      (isteğe bağlı: ELEVEN_VOICE_ID)

İkisi de yoksa hiçbir şey yapmaz; uygulama o hikayeler için iPhone'un kendi sesini kullanır.
Tek bir hikaye: python3 scripts/narrate.py <id>   ·   Sağlayıcıyı zorla: OZAN_TTS=azure|elevenlabs
"""
import json
import os
import pathlib
import sys
import time
import urllib.error
import urllib.request
from xml.sax.saxutils import escape

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from stories import ROOT, load  # noqa: E402

AUDIO = ROOT / "Audio"
CHUNK = 2400  # karakter; iki sağlayıcının da istek sınırının rahatça altında

PARA_PAUSE = 1.1   # paragraflar arası sessizlik (sn)
SECTION_PAUSE = 2.8  # '---' bölüm geçişi


def chunks(sections):
    """Paragrafları sınırı aşmadan gruplar. Her öğe: (metin, önündeki duraklama)."""
    units = []
    for si, sec in enumerate(sections):
        for pi, p in enumerate(sec):
            pause = 0 if (si == 0 and pi == 0) else (SECTION_PAUSE if pi == 0 else PARA_PAUSE)
            units.append((p, pause))
    out, cur, size = [], [], 0
    for u in units:
        if cur and size + len(u[0]) > CHUNK:
            out.append(cur)
            cur, size = [], 0
        cur.append(u)
        size += len(u[0])
    if cur:
        out.append(cur)
    return out


def post(url, headers, body, tries=4):
    for i in range(tries):
        req = urllib.request.Request(url, data=body, headers=headers, method="POST")
        try:
            with urllib.request.urlopen(req, timeout=180) as r:
                return r.read()
        except urllib.error.HTTPError as e:
            msg = e.read()[:300].decode(errors="replace")
            if e.code in (429, 500, 502, 503) and i < tries - 1:
                time.sleep(5 * (i + 1))
                continue
            raise RuntimeError(f"HTTP {e.code}: {msg}")
        except urllib.error.URLError:
            if i < tries - 1:
                time.sleep(5 * (i + 1))
                continue
            raise


# ---------------------------------------------------------------- Azure
def azure(units, first):
    key, region = os.environ["AZURE_SPEECH_KEY"], os.environ["AZURE_SPEECH_REGION"]
    voice = os.environ.get("AZURE_VOICE") or "tr-TR-EmelNeural"
    body = []
    if first:
        body.append('<break time="2000ms"/>')
    for text, pause in units:
        if pause:
            body.append(f'<break time="{int(pause * 1000)}ms"/>')
        body.append(f"<p>{escape(text)}</p>")
    ssml = (
        '<speak version="1.0" xmlns="http://www.w3.org/2001/10/synthesis" xml:lang="tr-TR">'
        f'<voice name="{voice}"><prosody rate="-14%" pitch="-3%">{"".join(body)}</prosody></voice></speak>'
    )
    return post(
        f"https://{region}.tts.speech.microsoft.com/cognitiveservices/v1",
        {
            "Ocp-Apim-Subscription-Key": key,
            "Content-Type": "application/ssml+xml",
            "X-Microsoft-OutputFormat": "audio-24khz-48kbitrate-mono-mp3",
            "User-Agent": "ozan-narrate",
        },
        ssml.encode("utf-8"),
    )


# ---------------------------------------------------------------- Edge (hesapsız)
def edge(sections):
    """Microsoft Edge'in sesli okuma servisi: Azure'un nöral sesleri, anahtar gerektirmez.
    Resmî bir API değildir; çalışmaz hale gelirse Azure ya da ElevenLabs anahtarı eklenir."""
    import asyncio
    import subprocess
    import tempfile

    import edge_tts

    voice = os.environ.get("EDGE_VOICE") or "tr-TR-EmelNeural"
    rate = os.environ.get("EDGE_RATE") or "-12%"
    pitch = os.environ.get("EDGE_PITCH") or "-4Hz"
    tmp = pathlib.Path(tempfile.mkdtemp())

    units = []
    for si, sec in enumerate(sections):
        for pi, p in enumerate(sec):
            pause = 2.0 if (si == 0 and pi == 0) else (SECTION_PAUSE if pi == 0 else PARA_PAUSE)
            units.append((p, pause))

    async def speak(i, text):
        path = tmp / f"p{i:04}.mp3"
        for attempt in range(5):
            try:
                await edge_tts.Communicate(text, voice, rate=rate, pitch=pitch).save(str(path))
                if path.exists() and path.stat().st_size > 0:
                    return path
            except Exception as e:  # ağ hatası, hız sınırı
                print(f"  tekrar deneniyor ({e.__class__.__name__})")
            await asyncio.sleep(3 * (attempt + 1))
        raise SystemExit("Edge seslendirmesi başarısız")

    async def run():
        out = []
        for i, (text, _) in enumerate(units):
            out.append(await speak(i, text))
            if (i + 1) % 10 == 0:
                print(f"  {i + 1}/{len(units)} paragraf ✓")
        return out

    files = asyncio.run(run())

    silences = {}
    def silence(sec):
        if sec not in silences:
            f = tmp / f"s{int(sec * 1000)}.mp3"
            subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "lavfi", "-i",
                            "anullsrc=r=24000:cl=mono", "-t", str(sec), "-b:a", "48k", str(f)], check=True)
            silences[sec] = f
        return silences[sec]

    lst = tmp / "list.txt"
    with lst.open("w") as fh:
        for (text, pause), f in zip(units, files):
            fh.write(f"file '{silence(pause)}'\nfile '{f}'\n")
        fh.write(f"file '{silence(3.0)}'\n")
    out = tmp / "out.mp3"
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "concat", "-safe", "0", "-i", str(lst),
                    "-ac", "1", "-ar", "24000", "-b:a", "48k", str(out)], check=True)
    return out.read_bytes()


# ---------------------------------------------------------------- ElevenLabs
def elevenlabs(units, first, prev_text="", next_text=""):
    key = os.environ["ELEVENLABS_API_KEY"]
    voice = os.environ.get("ELEVEN_VOICE_ID") or "JBFqnCBsd6RMkjVDRZzb"
    parts = ['<break time="2.0s" />'] if first else []
    for text, pause in units:
        if pause:
            parts.append(f'<break time="{min(pause, 3.0):.1f}s" />')
        parts.append(text)
    payload = {
        "text": " ".join(parts),
        "model_id": os.environ.get("ELEVEN_MODEL") or "eleven_multilingual_v2",
        "voice_settings": {"stability": 0.62, "similarity_boost": 0.75, "style": 0.08, "speed": 0.9},
        "previous_text": prev_text[-600:],
        "next_text": next_text[:600],
    }
    return post(
        f"https://api.elevenlabs.io/v1/text-to-speech/{voice}?output_format=mp3_44100_64",
        {"xi-api-key": key, "Content-Type": "application/json", "Accept": "audio/mpeg"},
        json.dumps(payload, ensure_ascii=False).encode("utf-8"),
    )


def render(s, prov):
    """Bir hikayenin tamamını seslendirir, mp3 baytlarını döndürür."""
    if prov == "edge":
        return edge(s["sections"])
    groups = chunks(s["sections"])
    audio = bytearray()
    for i, g in enumerate(groups):
        if prov == "azure":
            audio += azure(g, i == 0)
        else:
            prev = " ".join(t for t, _ in groups[i - 1]) if i else ""
            nxt = " ".join(t for t, _ in groups[i + 1]) if i + 1 < len(groups) else ""
            audio += elevenlabs(g, i == 0, prev, nxt)
        print(f"  parça {i + 1}/{len(groups)} ✓")
    return bytes(audio)


def provider(story=None):
    """Hangi servis seslendirecek? Öncelik: hikayenin kendi 'voice' satırı → OZAN_TTS → Azure anahtarı → Edge.
    ElevenLabs kotası küçük olduğu için yalnızca açıkça istenen hikayelerde kullanılır (voice: elevenlabs)."""
    wanted = ((story or {}).get("voice") or os.environ.get("OZAN_TTS") or "").lower()
    if wanted == "elevenlabs" and os.environ.get("ELEVENLABS_API_KEY"):
        return "elevenlabs"
    if wanted in ("azure", "") and os.environ.get("AZURE_SPEECH_KEY") and os.environ.get("AZURE_SPEECH_REGION"):
        return "azure"
    try:
        import edge_tts  # noqa: F401
        return "edge"
    except ImportError:
        return None


CODE = {"edge": "e", "azure": "a", "elevenlabs": "l"}


def main():
    prov = provider()
    if not prov:
        print("Seslendirme anahtarı tanımlı değil; atlanıyor (uygulama cihaz sesini kullanacak).")
        return
    only = set(sys.argv[1:])
    AUDIO.mkdir(exist_ok=True)
    total = 0
    for s in load():
        if only and s["id"] not in only:
            continue
        mp3, stamp = AUDIO / f"{s['id']}.mp3", AUDIO / f"{s['id']}.hash"
        if mp3.exists() and stamp.exists() and stamp.read_text().strip() == s["hash"]:
            print(f"= {s['title']}: hazır")
            continue
        print(f"> {s['title']}: {s['chars']} karakter, {prov}")
        audio = render(s, prov)
        mp3.write_bytes(bytes(audio))
        stamp.write_text(s["hash"])
        total += s["chars"]
        print(f"  -> {mp3.name} ({len(audio) // 1024} KB)")
    print(f"Bu çalıştırmada seslendirilen: {total} karakter")


if __name__ == "__main__":
    main()
