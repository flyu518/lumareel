from pathlib import Path

ROOT = Path(__file__).resolve().parent
SRC = ROOT / "src"
template = (SRC / "index.template.html").read_text(encoding="utf-8")
css = (SRC / "styles.css").read_text(encoding="utf-8")
js = (SRC / "app.js").read_text(encoding="utf-8")

html = template.replace("/* __INLINE_CSS__ */", css).replace("/* __INLINE_JS__ */", js)
out = ROOT / "index.html"
out.write_text(html, encoding="utf-8")
print(f"built {out} ({out.stat().st_size:,} bytes)")
