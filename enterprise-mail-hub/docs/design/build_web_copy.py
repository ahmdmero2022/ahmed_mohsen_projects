#!/usr/bin/env python3
"""Builds the online copy of the design document for the prototype: prototype/docs/.

The copy leaves out internal names of the house authentication package and replaces
section 9.2 (its security findings) with a short note. Run after build_docs.sh:
    python3 docs/design/build_web_copy.py
Needs pandoc, Graphviz (dot) and Pillow."""
import pathlib, re, shutil, subprocess, tempfile
from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parents[2]
DESIGN, OUT = ROOT / "docs/design", ROOT / "prototype/docs"
CHECK = re.compile(r"pkg_security|\bAUTH\.|\bauths\b|12345678|ready_flag|Authenticate_User_|Process_Login_|\bAUTH\b", re.I)

s = (DESIGN / "EMH_Design_Document.md").read_text()
for f in ["01_tables", "02_indexes", "04_triggers", "05_views"]:
    s += f"\n## {f}.sql\n\n```sql\n" + (ROOT / f"database/{f}.sql").read_text() + "\n```\n"
s += ("\n# Appendix C — APEX build guide\n\nThis appendix is `apex/APEX_BUILD_GUIDE.md`, included as it stands.\n\n"
      + (ROOT / "apex/APEX_BUILD_GUIDE.md").read_text().split("\n", 1)[1])

a = s.index("## 9.2 Findings on the house authentication package"); b = s.index("\n#", a + 5)
s = s[:a] + """## 9.2 Findings on the house authentication package

EMH signs users in through the organisation's shared authentication package. The full design
document lists the security findings on that package and the fixes to make before go-live.
They are left out of this online copy.
""" + s[b:]
for old, new in [
    ("package (`AUTH.Pkg_Security`); the employee", "package; the employee"),
    ("`AUTH.USERS`", "the house user table"),
    ("*EMH Custom (AUTH.Pkg_Security)*", "*EMH Custom*"),
    ("the hardened `AUTH.Pkg_Security.authenticate` is\n   installed", "the hardened `authenticate` function of the house package is\n   installed"),
    ("| Name | EMH Custom (AUTH.Pkg_Security) |", "| Name | EMH Custom |"),
    ("| `auth.pkg_security.authenticate` |", "| `authenticate` function of the house authentication package |"),
    ("calls `auth.pkg_security.post_auth` when", "calls the house package's `post_auth` when"),
    ("version of `AUTH.Pkg_Security`", "version of the house authentication package"),
    ("without the AUTH package", "without the house package"),
    ("The legacy `Authenticate_User_` /\n> `Process_Login_` pair has known security issues — see section 9 of the design document.",
     "The legacy sign-in functions have known security issues — see section 9.2."),
]:
    if old not in s: raise SystemExit(f"redaction text not found (the source changed?): {old!r}")
    s = s.replace(old, new)
left = [l for l in s.split("\n") if CHECK.search(l)]
if left: raise SystemExit("internal names left after redaction:\n" + "\n".join(left))

with tempfile.TemporaryDirectory() as tmp:
    tmp = pathlib.Path(tmp)
    dot = (ROOT / "docs/diagrams/architecture.dot").read_text()
    dot = dot.replace("AUTH.Pkg_Security\\n(house authentication)", "House authentication\\npackage")
    if re.search(r"pkg_security", dot, re.I): raise SystemExit("architecture diagram still names the package")
    (tmp / "arch.dot").write_text(dot)
    subprocess.run(["dot", "-Tpng", "-Gdpi=150", str(tmp / "arch.dot"), "-o", str(tmp / "arch.png")], check=True)

    if OUT.exists(): shutil.rmtree(OUT)
    (OUT / "img").mkdir(parents=True)
    def image(m):
        alt, path = m.group(1), m.group(2)
        name = path.replace("../", "").replace("/", "_").rsplit(".", 1)[0]
        src = tmp / "arch.png" if path == "../diagrams/architecture.png" else ROOT / "docs" / path[3:]
        im = Image.open(src)
        if im.mode in ("P", "LA"): im = im.convert("RGBA")
        if im.width > 1800: im = im.resize((1800, round(im.height * 1800 / im.width)), Image.LANCZOS)
        im.save(OUT / "img" / f"{name}.webp", quality=82, method=6)
        return f"![{alt}](img/{name}.webp)"
    s = re.sub(r"!\[([^\]]*)\]\((\.\./[^)]+)\)", image, s)
    (tmp / "web.md").write_text(s)

    css = (DESIGN / "doc.css").read_text().replace("../../apex/static/fonts/", "../fonts/")
    css += """
pre { font-size: .8rem; }
.webbar { position: sticky; top: 0; z-index: 5; display: flex; justify-content: space-between; align-items: center; gap: 1rem;
  margin: -2.5rem -1.5rem 2rem; padding: .7rem 1.5rem; background: #24439c; color: #fff; border-bottom: 3px solid #c9a227; font-weight: 600; }
.webbar a { color: #fff; }
.webnote { background: #f8f0d6; border-left: 4px solid #c9a227; padding: .6rem 1rem; border-radius: 4px; font-size: .9rem; }
@media (max-width: 40rem) { body { padding: 0 1rem; } .webbar { margin: -2.5rem -1rem 1.5rem; padding: .7rem 1rem; } }
"""
    (OUT / "doc.css").write_text(css)
    subprocess.run(["pandoc", str(tmp / "web.md"), "-o", str(OUT / "design.html"), "--standalone", "--toc", "--toc-depth=2",
                    "--css=doc.css", f"--include-before-body={DESIGN / 'web_bar.html'}", "--highlight-style=tango",
                    "--metadata", "lang=en", "--metadata", "pagetitle=EMH design document"], check=True)

text = re.sub(r"<[^>]+>", "", (OUT / "design.html").read_text())
if CHECK.search(text): raise SystemExit("internal names found in the built page")
print(f"built {OUT / 'design.html'} with {len(list((OUT / 'img').iterdir()))} images")
