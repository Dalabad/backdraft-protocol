#!/usr/bin/env python3
"""Printable key list (A4 landscape PDF): the game logo, the All keys keyboard and every
key binding grouped as on the help card.

Input is what tools/key_sheet.gd writes (keys_<lang>.png and keys_<lang>.json); the page
is laid out in HTML and printed with headless Chrome.
    python3 tools/key_sheet_pdf.py <sheet dir> <lang> <out.pdf>
"""
import html
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
UI = ROOT / "assets" / "ui"
FONT = ROOT / "assets" / "fonts" / "LilitaOne-Regular.ttf"
COLUMNS = [[0, 4], [1], [2, 3]]  # group indices per column (key_map.GROUP_ORDER)


def key_caps(keys, color):
    return "".join(f'<span class="cap" style="border-color:#{color}">{html.escape(k)}</span>' for k in keys)


def page(data, png):
    # Three columns of about equal height: Camera and Screens, Vehicles, Crew and Time.
    cols = ""
    for idx in COLUMNS:
        cols += '<div class="col">' + "".join(group(data["groups"][i]) for i in idx) + "</div>"
    return PAGE.format(lang=data["lang"], font=FONT.as_uri(), helmet=(UI / "logo_helmet.svg").as_uri(),
                       ribbon=(UI / "title_ribbon.svg").as_uri(), heading=html.escape(data["heading"]),
                       board=png.as_uri(), cols=cols)


def group(g):
    """One job group: its colour and name, then a row per job (keys | name and text)."""
    rows = "".join(
        f'<tr><td class="keys">{key_caps(r["keys"], g["color"])}</td>'
        f'<td><b>{html.escape(r["title"])}</b><br><span class="text">{html.escape(r["text"])}</span></td></tr>'
        for r in g["rows"])
    return (f'<section><h2><span class="dot" style="background:#{g["color"]}"></span>{html.escape(g["name"])}</h2>'
            f'<table>{rows}</table></section>')


PAGE = """<!doctype html>
<html lang="{lang}"><head><meta charset="utf-8">
<style>
@font-face {{ font-family: Lilita; src: url('{font}'); }}
@page {{ size: A4 landscape; margin: 8mm 12mm; }}
body {{ margin: 0; font-family: 'Nunito', 'Segoe UI', Arial, sans-serif; color: #2b1a12; }}
header {{ display: flex; align-items: center; gap: 8mm; margin-bottom: 2mm; }}
.logo {{ display: flex; align-items: center; gap: 3mm; }}
.logo img.helmet {{ width: 20mm; height: 20mm; }}
.words {{ display: flex; flex-direction: column; align-items: center; }}
.title {{ font-family: Lilita; font-size: 30pt; line-height: 1; color: #fffaf2;
  -webkit-text-stroke: 1.6mm #c41f17; paint-order: stroke fill; text-shadow: 0 1.2mm 0 #4a0805; }}
.ribbon {{ position: relative; width: 36mm; height: 7.2mm; margin-top: -0.5mm; }}
.ribbon img {{ width: 100%; height: 100%; }}
.ribbon span {{ position: absolute; inset: 0 0 1.2mm 0; display: flex; align-items: center; justify-content: center;
  font-family: Lilita; font-size: 10pt; letter-spacing: 1mm; color: #ffd140; }}
h1 {{ margin: 0; font-size: 22pt; flex-grow: 1; text-align: right; }}
.board {{ width: 63%; display: block; margin: 0 auto 3mm; }}
main {{ display: flex; gap: 7mm; }}
.col {{ flex: 1 1 0; min-width: 0; }}
section {{ break-inside: avoid; margin-bottom: 2mm; }}
h2 {{ font-size: 12pt; margin: 0 0 1mm; display: flex; align-items: center; gap: 2mm; }}
.dot {{ width: 4mm; height: 4mm; border-radius: 1mm; display: inline-block; }}
table {{ border-collapse: collapse; width: 100%; }}
tr {{ break-inside: avoid; }}
td {{ vertical-align: top; padding: 0.5mm 0; font-size: 8.5pt; line-height: 1.25; border-top: 0.2mm solid #e6dccd; }}
td.keys {{ width: 21mm; padding-right: 2mm; }}
.cap {{ display: inline-block; min-width: 3.6mm; padding: 0 1mm; margin: 0 0.6mm 0.6mm 0; border: 0.4mm solid; border-radius: 1mm;
  text-align: center; font-weight: 700; font-size: 8pt; background: #fff; }}
.text {{ color: #5a4636; }}
</style></head><body>
<header>
  <div class="logo">
    <img class="helmet" src="{helmet}">
    <div class="words"><div class="title">BACKDRAFT</div>
      <div class="ribbon"><img src="{ribbon}"><span>PROTOCOL</span></div></div>
  </div>
  <h1>{heading}</h1>
</header>
<img class="board" src="{board}">
<main>{cols}</main>
</body></html>"""


def main():
    sheet, lang, out = pathlib.Path(sys.argv[1]), sys.argv[2], pathlib.Path(sys.argv[3]).resolve()
    data = json.loads((sheet / f"keys_{lang}.json").read_text(encoding="utf-8"))
    chrome = shutil.which("google-chrome") or shutil.which("chromium") or shutil.which("chromium-browser")
    if not chrome:
        sys.exit("needs google-chrome or chromium")
    with tempfile.TemporaryDirectory() as tmp:
        src = pathlib.Path(tmp) / "keys.html"
        src.write_text(page(data, (sheet / f"keys_{lang}.png").resolve()), encoding="utf-8")
        subprocess.run([chrome, "--headless", "--disable-gpu", "--no-pdf-header-footer", "--allow-file-access-from-files",
                        f"--print-to-pdf={out}", src.as_uri()], check=True, capture_output=True)
    print(out)


if __name__ == "__main__":
    main()
