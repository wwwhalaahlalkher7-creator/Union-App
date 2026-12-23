from pathlib import Path
import json
import re
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
PORTAL = ROOT / "web/portal"
manifest = json.loads((PORTAL / "site.webmanifest").read_text(encoding="utf-8"))
worker = (PORTAL / "sw.js").read_text(encoding="utf-8")
icons_js = (PORTAL / "icons.js").read_text(encoding="utf-8")
icons_svg = ET.parse(PORTAL / "icons.svg").getroot()
worker_csp = (PORTAL / "worker/index.js").read_text(encoding="utf-8")

checks = {}
checks["manifest has Arabic RTL standalone metadata"] = (
    manifest.get("lang") == "ar" and manifest.get("dir") == "rtl"
    and manifest.get("display") == "standalone" and manifest.get("scope") == "/"
)
checks["manifest icons exist"] = all((PORTAL / icon["src"].lstrip("/")).is_file() for icon in manifest.get("icons", []))
checks["offline fallback exists"] = (PORTAL / "offline.html").is_file()
core_match = re.search(r"const CORE_ASSETS = \[([\s\S]*?)\];", worker)
core_assets = re.findall(r"'([^']+)'", core_match.group(1)) if core_match else []
checks["every precached shell path exists"] = bool(core_assets) and all(
    (PORTAL / ("index.html" if item == "/" else item.lstrip("/"))).is_file()
    for item in core_assets
)
core_bytes = sum(
    (PORTAL / ("index.html" if item == "/" else item.lstrip("/"))).stat().st_size
    for item in core_assets
    if (PORTAL / ("index.html" if item == "/" else item.lstrip("/"))).is_file()
)
checks["offline shell precache stays below 1 MiB"] = core_bytes <= 1024 * 1024
checks["service worker precaches only local root-scoped shell paths"] = (
    "const CORE_ASSETS" in worker and "url.origin !== self.location.origin" in worker
    and "request.method !== 'GET'" in worker and "url.pathname.startsWith('/api/')" in worker
    and "url.pathname.startsWith('/admin/')" in worker
)
checks["service worker provides network-first navigation fallback"] = (
    "request.mode === 'navigate'" in worker and "caches.match('/offline.html')" in worker
)
checks["service worker has a versioned shell cache"] = bool(re.search(r"const CACHE_NAME = 'trinex-public-shell-v\d+';", worker))
release_page = (PORTAL / "download.html").read_text(encoding="utf-8")
checks["download page exposes stable official APK and ZIP URLs in static HTML"] = (
    'name="app-release-apk-url" content="https://github.com/wwwhalaahlalkher7-creator/Union-App/releases/latest/download/TRINEX.apk"' in release_page
    and 'name="app-release-zip-url" content="https://github.com/wwwhalaahlalkher7-creator/Union-App/releases/latest/download/TRINEX.zip"' in release_page
    and 'id="downloadButton" href="https://github.com/wwwhalaahlalkher7-creator/Union-App/releases/latest/download/TRINEX.apk"' in release_page
)
release_workflow = (ROOT / ".github/workflows/release.yml").read_text(encoding="utf-8")
# The release workflow is deliberately independent of website availability,
# so it must gate on the published GitHub Release assets instead.
checks["production release verifies the published GitHub Release assets"] = (
    "Verify published GitHub Release" in release_workflow
    and "for asset in TRINEX.apk TRINEX.zip SHA256SUMS.txt" in release_workflow
)
checks["icon SVG sprite parses and has symbols"] = (
    icons_svg.tag.endswith("svg") and bool(icons_svg.findall("{http://www.w3.org/2000/svg}symbol"))
)
checks["icon adapter uses local SVG sprite"] = "'/icons.svg#'" in icons_js and "MutationObserver" in icons_js

symbol_ids = {node.attrib.get("id") for node in icons_svg.findall("{http://www.w3.org/2000/svg}symbol")}
icon_map_match = re.search(r"const iconMap = (\{.*?\});", icons_js)
icon_map = json.loads(icon_map_match.group(1)) if icon_map_match else {}
checks["all referenced icon classes have SVG symbols"] = bool(icon_map) and all(target in symbol_ids for target in icon_map.values())

html_pages = [p for p in PORTAL.glob("*.html") if p.name not in {"offline.html", "events.html"}]
for page in html_pages:
    text = page.read_text(encoding="utf-8")
    checks[f"{page.name} links PWA manifest"] = 'rel="manifest"' in text and "site.webmanifest" in text
    checks[f"{page.name} registers PWA and local icons"] = "pwa.js" in text and "icons.js" in text and "icons.css" in text

external_assets = []
for path in [*PORTAL.glob("*.html"), *PORTAL.glob("*.css")]:
    content = path.read_text(encoding="utf-8")
    if re.search(r"https://(?:fonts\.googleapis\.com|fonts\.gstatic\.com|cdnjs\.cloudflare\.com)", content, re.I):
        external_assets.append(path.name)
checks["no Google Fonts or Font Awesome CDN dependencies"] = not external_assets
checks["site font stack uses system UI fallback"] = "--font-ui: system-ui" in (PORTAL / "ui-pro.css").read_text()
checks["Worker CSP no longer permits external font/icon CDNs"] = (
    "fonts.googleapis.com" not in worker_csp and "cdnjs.cloudflare.com" not in worker_csp
    and "font-src 'self' data:" in worker_csp
)
checks["InfinityFree MIME and service-worker update headers present"] = (
    "application/manifest+json" in (PORTAL / ".htaccess").read_text()
    and "image/webp" in (PORTAL / ".htaccess").read_text()
    and "sw\\.js" in (PORTAL / ".htaccess").read_text()
)
checks["HTML files have clean head markup"] = all(
    "\x01" not in page.read_text(encoding="utf-8")
    and page.read_text(encoding="utf-8").lower().count("</head>") == 1
    for page in PORTAL.glob("*.html")
)
checks["large legacy icon images are optimized"] = (
    (PORTAL / "favicon.png").stat().st_size < 50 * 1024
    and (PORTAL / "apple-touch-icon.png").stat().st_size < 100 * 1024
    and (PORTAL / "app-icon.webp").is_file()
    and not (PORTAL / "app-icon.png").exists()
)

failed = [name for name, passed in checks.items() if not passed]
for name, passed in checks.items():
    print(("PASS " if passed else "FAIL ") + name)
if failed:
    raise SystemExit("PORTAL PWA CHECK FAILED: " + "; ".join(failed))
dist = ROOT / "dist"
if dist.exists():
    missing_dist = [item for item in core_assets if not (dist / ("index.html" if item == "/" else item.lstrip("/"))).is_file()]
    checks["built distribution contains the full offline shell"] = not missing_dist
    if missing_dist:
        print("Missing dist assets: " + ", ".join(missing_dist))
    failed = [name for name, passed in checks.items() if not passed]
    for name, passed in checks.items():
        if name == "built distribution contains the full offline shell":
            print(("PASS " if passed else "FAIL ") + name)
    if failed:
        raise SystemExit("PORTAL PWA CHECK FAILED: " + "; ".join(failed))
print(f"PORTAL PWA CHECK PASSED: {len(checks)} assertions across {len(html_pages)} HTML pages")
