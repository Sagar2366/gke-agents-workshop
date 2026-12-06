#!/usr/bin/env python3
"""Turn codelab.md (claat markdown) into a single-file page that copies the look of
Google's own codelabs (styles taken from github.com/googlecodelabs/tools, Apache 2.0).
Usage: python3 build_codelab.py   ->  writes codelab.html next to codelab.md
"""
import base64, html, os, re
import markdown
from pygments import highlight
from pygments.formatters import HtmlFormatter
from pygments.lexers import get_lexer_by_name, guess_lexer
from pygments.token import Token

HERE = os.path.dirname(os.path.abspath(__file__))
src = open(os.path.join(HERE, "codelab.md"), encoding="utf-8").read()

head, _, rest = src.partition("\n\n")
meta = dict(l.split(": ", 1) for l in head.splitlines() if ": " in l)
title = re.search(r"^# (.+)$", rest, re.M).group(1)
body = rest.split("\n", 1)[1]

parts = re.split(r"^## (.+)$", body, flags=re.M)
steps = []
for i in range(1, len(parts), 2):
    name, text = parts[i].strip(), parts[i + 1]
    m = re.search(r"^Duration: (\d+):(\d+):\d+\s*$", text, re.M)
    mins = int(m.group(1)) * 60 + int(m.group(2)) if m else 0
    text = re.sub(r"^Duration: .*$", "", text, flags=re.M)
    steps.append((re.sub(r"^\d+\.\s*", "", name), mins, text.strip()))

# ---- code highlighting using Google's palette (prettify class names) ----
CLASS = {Token.Comment: "com", Token.Literal.String: "str", Token.Keyword: "kwd",
         Token.Name.Builtin: "kwd", Token.Name.Tag: "tag", Token.Name.Attribute: "atn",
         Token.Literal.Number: "lit", Token.Name.Class: "typ", Token.Name.Function: "typ"}
def cls_for(tt):
    while tt is not Token:
        if tt in CLASS: return CLASS[tt]
        tt = tt.parent
    return "pln"

def hilite(code, lang):
    try:
        lex = get_lexer_by_name(lang) if lang else get_lexer_by_name("bash")
    except Exception:
        lex = get_lexer_by_name("bash")
    out = []
    for tt, val in lex.get_tokens(code):
        out.append(f'<span class="{cls_for(tt)}">{html.escape(val)}</span>' if val.strip() else html.escape(val))
    return "".join(out).rstrip("\n")

def render(t):
    # callouts: Positive -> aside.special (green), Negative -> aside.warning (amber), as claat does
    def sub(m):
        cls = "special" if m.group(1) == "Positive" else "warning"
        return f'\n\n<aside class="{cls}">{markdown.markdown(m.group(2).replace(chr(10), " "))}</aside>\n\n'
    t = re.sub(r"^(Positive|Negative)\n: (.*(?:\n(?!\n).*)*)", sub, t, flags=re.M)
    # pull fenced code out first so markdown never touches it
    blocks = []
    def grab(m):
        blocks.append(hilite(m.group(2), m.group(1) or "bash"))
        return f"\n\nCODEBLOCK{len(blocks)-1}END\n\n"
    t = re.sub(r"^```(\w*)\n(.*?)^```", grab, t, flags=re.S | re.M)
    h = markdown.markdown(t, extensions=["tables", "sane_lists"])
    h = re.sub(r"<p>CODEBLOCK(\d+)END</p>",
               lambda m: f'<div class="code"><button class="copy" title="Copy"><svg width="18" height="18" viewBox="0 0 24 24"><path fill="#BDC1C6" d="M16 1H4a2 2 0 00-2 2v14h2V3h12V1zm3 4H8a2 2 0 00-2 2v14a2 2 0 002 2h11a2 2 0 002-2V7a2 2 0 00-2-2zm0 16H8V7h11v14z"/></svg></button><pre><code>{blocks[int(m.group(1))]}</code></pre></div>', h)
    # images: inline the svg so the page is one file
    def img(m):
        path = os.path.join(HERE, m.group(1))
        b64 = base64.b64encode(open(path, "rb").read()).decode()
        return f'<div class="image-container"><img alt="{m.group(2)}" src="data:image/svg+xml;base64,{b64}"></div>'
    h = re.sub(r'<img alt="([^"]*)" src="([^"]+\.svg)" ?/?>',
               lambda m: img(type("M", (), {"group": lambda s, i: {1: m.group(2), 2: m.group(1)}[i]})()), h)
    return h

total = sum(s[1] for s in steps)
nav = "".join(f'<li><a href="#{i}"><span class="step">{html.escape(n)}</span></a></li>' for i, (n, _, _) in enumerate(steps))
sections = "".join(
    f'<google-codelab-step label="{html.escape(n)}" data-mins="{m}"><div class="instructions"><div class="inner">'
    f'<h2 class="step-title">{html.escape(n)}</h2>{render(t)}</div></div></google-codelab-step>'
    for n, m, t in steps)

css = open(os.path.join(HERE, "codelab.css"), encoding="utf-8").read()
js = open(os.path.join(HERE, "codelab.js"), encoding="utf-8").read()
page = f"""<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{html.escape(title)}</title>
<link rel="stylesheet" href="https://fonts.googleapis.com/css?family=Google+Sans:400,500,600|Roboto:300,400,500|Source+Code+Pro:400|Material+Icons">
<style>{css}</style></head><body>
<google-codelab>
 <div id="codelab-title">
  <div id="codelab-nav-buttons"><a id="menu" href="#" title="Menu"><svg width="24" height="24" viewBox="0 0 24 24"><path fill="#3C4043" d="M3 18h18v-2H3v2zm0-5h18v-2H3v2zm0-7v2h18V6H3z"/></svg></a></div>
  <h1><a href="#0">{html.escape(title)}</a></h1>
  <div class="time-remaining"><svg width="22" height="22" viewBox="0 0 24 24" style="margin-right:6px"><path fill="#3C4043" d="M12 2a10 10 0 100 20 10 10 0 000-20zm0 18a8 8 0 110-16 8 8 0 010 16zm.5-13H11v6l5.2 3.2.8-1.3-4.5-2.7V7z"/></svg><span id="left">{total} min remaining</span></div>
 </div>
 <div id="main">
  <div id="steps">{sections}</div>
  <div id="controls"><div id="fabs">
   <a id="previous-step" href="#">Back</a><a id="next-step" href="#">Next</a><a id="done" href="#" style="display:none">Done</a>
  </div></div>
 </div>
 <div id="drawer"><div class="steps"><ol>{nav}</ol></div></div>
 <div class="metadata">Last updated: Dec 2026 &middot; Authors: {html.escape(meta.get('authors',''))}</div>
</google-codelab>
<script>const MINS={[s[1] for s in steps]};{js}</script></body></html>"""

out = os.path.join(HERE, "codelab.html")
open(out, "w", encoding="utf-8").write(page)
print("wrote", out, f"({len(steps)} steps, {total} min)")
