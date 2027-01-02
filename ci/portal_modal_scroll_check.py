#!/usr/bin/env python3
"""Regression checks for isolated, touch-scrollable portal detail dialogs."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PORTAL = ROOT / "web" / "portal"
css = (PORTAL / "ui-pro.css").read_text(encoding="utf-8")
js = (PORTAL / "ui-pro.js").read_text(encoding="utf-8")

checks = {
    "backdrop does not become the scrolling surface": "overflow: hidden !important;\n  overscroll-behavior: none;" in css,
    "detail content body owns vertical scrolling": ".news-modal-body {" in css and "overflow-y: auto;" in css,
    "outer dialog shell cannot steal content scrolling": "overflow: hidden !important;" in css and "Scrolling belongs to .news-modal-body" in css,
    "detail body supports momentum scrolling on touch devices": "-webkit-overflow-scrolling: touch;" in css,
    "detail body contains scroll chaining": "overscroll-behavior-y: contain;" in css,
    "mobile detail body is bounded to dynamic viewport height": "max-height: none;" in css and "height: 100dvh;" in css,
    "background lock does not fix the body": "body.style.position = 'fixed'" not in js,
    "background lock restores root and body overflow": "root.style.overflow = previousScrollStyles.rootOverflow;" in js and "body.style.overflow = previousScrollStyles.bodyOverflow;" in js,
}

for page in ("news.html", "activities.html", "Injazat.html"):
    html = (PORTAL / page).read_text(encoding="utf-8")
    checks[f"{page} requests fresh shared modal assets"] = "ui-pro.css?v=9" in html and "ui-pro.js?v=8" in html
    checks[f"{page} exposes the shared inner scroll body"] = "class=\"news-modal-body\"" in html

failed = [name for name, passed in checks.items() if not passed]
for name, passed in checks.items():
    print(("PASS" if passed else "FAIL") + " " + name)
if failed:
    raise SystemExit(f"PORTAL MODAL SCROLL CHECK FAILED: {len(failed)} assertion(s)")
print(f"PORTAL MODAL SCROLL CHECK PASSED: {len(checks)} assertions")
