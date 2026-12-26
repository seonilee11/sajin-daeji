# 사진대지 만들기 / Copyright (C) 2026 HS LABS / SPDX-License-Identifier: GPL-3.0-only
# 계약서 불러오기 화면과 한글 양식을 각 HTML에 넣는다. 실행: python3 src/build.py
import base64, re
from pathlib import Path
SRC = Path(__file__).resolve().parent
ROOT = SRC.parent
A, B = "<!--CONTRACT-->", "<!--/CONTRACT-->"
read = lambda p: p.read_text(encoding="utf-8")
panel = A + read(SRC / "contract-panel.html").replace("/*CONTRACT_JS*/", read(SRC / "contract.js")) + B

def add_panel(html):
    assert html.count(A) == 1 and html.count(B) == 1, "계약서 자리 표시가 없습니다."
    return html[:html.index(A)] + panel + html[html.index(B) + len(B):]

def write(path, text):
    path.write_text(text, encoding="utf-8", newline="\n")
    print(path.name, len(text))

for name in ("before-after-excel", "before-during-after-excel", "manual-excel"):
    p = ROOT / f"{name}.html"
    write(p, add_panel(read(p)))
tpl = base64.b64encode((SRC / "template.hwpx").read_bytes()).decode()
html = add_panel(read(SRC / "before-after-hwpx.src.html"))
html = html.replace("<!--HWPX_TEMPLATE-->", '<script>window.__HWPX_TEMPLATE="' + tpl + '";</script>')
write(ROOT / "before-after-hwpx.html", html)
