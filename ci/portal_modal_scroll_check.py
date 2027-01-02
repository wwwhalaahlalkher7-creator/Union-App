#!/usr/bin/env python3
"""Regression checks for isolated, touch-scrollable portal detail dialogs."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PORTAL = ROOT / "web" / "portal"
css = (PORTAL / "ui-pro.css").read_text(encoding="utf-8")
js = (PORTAL / "ui-pro.js").read_text(encoding="utf-8")
sw = (PORTAL / "sw.js").read_text(encoding="utf-8")

checks = {
    "news backdrop does not scroll": "overflow: hidden !important;\n  overscroll-behavior: none;" in css,
    "news body remains the working scroll owner": ".news-modal-body {" in css and "overflow-y: auto;" in css,
    "news body supports touch momentum": "-webkit-overflow-scrolling: touch;" in css,
    "modal lock does not fix body position": "body.style.position = 'fixed'" not in js,
    "modal lock restores root and body overflow": "root.style.overflow = previousScrollStyles.rootOverflow;" in js and "body.style.overflow = previousScrollStyles.bodyOverflow;" in js,
    "service worker cache invalidated": "trinex-public-shell-v7" in sw,
}

for page, modal in (("activities.html", "activity-details-modal"), ("Injazat.html", "achievement-details-modal")):
    html = (PORTAL / page).read_text(encoding="utf-8")
    checks[f"{page} requests corrected CSS"] = "ui-pro.css?v=11" in html
    checks[f"{page} defines the expected dialog"] = modal in html
    checks[f"{page} uses scrollable outer dialog"] = modal in css and "overflow-y: auto !important;" in css
    checks[f"{page} leaves inner content unbounded"] = modal in css and "overflow: visible !important;" in css
    checks[f"{page} disables transformed card compositing"] = "transform: none !important;" in css and modal in css

news = (PORTAL / "news.html").read_text(encoding="utf-8")
checks["news page requests updated shared CSS"] = "ui-pro.css?v=11" in news
news_script = news[news.find("function openNewsModal"):news.find("function closeNewsModal")]
checks["news image is injected inside the scrollable body"] = (
    '<div class="news-modal-body">\n                    ${imageSection}' in news_script
)
checks["news image is not a sibling of the scrollable body"] = (
    "${imageSection}\n                <div class=\"news-modal-body\"" not in news_script
)
checks["news image preserves full-bleed scroll-body layout"] = (
    ".news-modal-body > .news-modal-image-wrap" in css
    and "width: calc(100% + 52px);" in css
    and "-webkit-overflow-scrolling: touch;" in css
)

failed = [name for name, passed in checks.items() if not passed]
for name, passed in checks.items():
    print(("PASS" if passed else "FAIL") + " " + name)
if failed:
    raise SystemExit(f"PORTAL MODAL SCROLL CHECK FAILED: {len(failed)} assertion(s)")
print(f"PORTAL MODAL SCROLL CHECK PASSED: {len(checks)} assertions")
