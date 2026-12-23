from pathlib import Path

replacements = {
    "لم تشغّل أي أغنية": "لم تشغّل أي صوت",
    "الأغنية الحالية": "المقطع الصوتي الحالي",
    "أُضيفت الأغنية": "أُضيف الصوت",
    "الأغنية موجودة": "الصوت موجود",
    "أغنية محلية": "صوت محلي",
    "الأغاني": "الأصوات",
    "أغاني": "أصوات",
    "أغنية": "صوت",
}
for path in Path("lib/features").rglob("*.dart"):
    original = path.read_text(encoding="utf-8")
    updated = original
    for old, new in replacements.items():
        updated = updated.replace(old, new)
    if updated != original:
        path.write_text(updated, encoding="utf-8")
