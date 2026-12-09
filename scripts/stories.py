"""Stories/*.md dosyalarını okur. Hem kütüphane üreticisi hem seslendirme betiği kullanır."""
import hashlib
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
STORIES = ROOT / "Stories"


def load():
    out = []
    for p in sorted(STORIES.glob("*.md")):
        raw = p.read_text(encoding="utf-8")
        m = re.match(r"^---\n(.*?)\n---\n(.*)$", raw, re.S)
        if not m:
            raise SystemExit(f"Başlık bloğu yok: {p.name}")
        meta = {}
        for line in m.group(1).splitlines():
            k, _, v = line.partition(":")
            meta[k.strip()] = v.strip()
        # Bölümler '---' ile ayrılır; bölüm içindeki boş satırlar paragraf sınırıdır.
        sections = []
        for sec in re.split(r"\n\s*---\s*\n", m.group(2).strip()):
            paras = [re.sub(r"\s+", " ", x).strip() for x in re.split(r"\n\s*\n", sec)]
            paras = [x for x in paras if x]
            if paras:
                sections.append(paras)
        text = "\n\n".join("\n\n".join(s) for s in sections)
        meta.update(
            sections=sections,
            words=len(text.split()),
            chars=len(text),
            hash=hashlib.sha1(text.encode("utf-8")).hexdigest()[:10],
            order=len(out),
        )
        out.append(meta)
    return out
