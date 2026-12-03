#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 1 ]]; then
  echo "Usage: $0 <chromium-src>" >&2
  exit 2
fi

python3 - "$1" "$(dirname -- "$0")" <<'PY'
import re
import sys
from pathlib import Path
from xml.etree import ElementTree

src, assets = map(Path, sys.argv[1:])
theme = Path("chrome/app/theme")
logos = {}
for directory, sizes in (
    ("chromium", (16, 24, 48, 64, 128, 256)),
    ("chromium/linux", (24, 48, 64, 128, 256)),
    ("default_100_percent/chromium", (16, 32)),
    ("default_100_percent/chromium/linux", (16, 32)),
):
    for size in sizes:
        name = f"product_logo_{size}.png"
        logos[theme / directory / name] = name

logos[theme / "default_200_percent/chromium/product_logo_16.png"] = "product_logo_32.png"
logos[theme / "default_200_percent/chromium/product_logo_32.png"] = "product_logo_64.png"
logos[theme / "chromium/product_logo_22_mono.png"] = "product_logo_22_mono.png"
logos[theme / "chromium/linux/product_logo_32.xpm"] = "product_logo_32.xpm"
logos[theme / "chromium/product_logo.svg"] = "tachyon-browser.svg"
logos[theme / "chromium/product_logo_animation.svg"] = "tachyon-browser.svg"
for variant in ("", "_white"):
    name = f"product_logo_name_22{variant}"
    logos[theme / f"default_100_percent/chromium/{name}.png"] = f"{name}.png"
    logos[theme / f"default_200_percent/chromium/{name}.png"] = f"{name}@2x.png"

branding = theme / "chromium/BRANDING"
names = {
    "COMPANY_FULLNAME": "Tachyon",
    "COMPANY_SHORTNAME": "Tachyon",
    "PRODUCT_FULLNAME": "Tachyon",
    "PRODUCT_SHORTNAME": "Tachyon",
    "PRODUCT_INSTALLER_FULLNAME": "Tachyon Installer",
    "PRODUCT_INSTALLER_SHORTNAME": "Tachyon Installer",
    "MAC_BUNDLE_ID": "dev.tachyon.browser",
}
string_files = (
    "chrome/app/chromium_strings.grd",
    "chrome/app/password_manager_ui_strings.grdp",
    "chrome/app/settings_chromium_strings.grdp",
    "components/autofill_payments_strings.grdp",
    "components/autofill_strings.grdp",
    "components/components_chromium_strings.grd",
    "components/management_strings.grdp",
    "components/new_or_sad_tab_strings.grdp",
    "components/page_info_strings.grdp",
    "components/password_manager_strings.grdp",
    "components/privacy_sandbox_strings.grd",
    "components/reset_password_strings.grdp",
    "components/search_engine_choice_strings.grdp",
    "components/security_interstitials_strings.grdp",
    "components/ssl_errors_strings.grdp",
)

# Keep message metadata, placeholder examples, and references to the upstream project.
messages = re.compile(r"(<message\b[^>]*>)(.*?)(</message>)", re.DOTALL)
product = re.compile(
    r"(?P<markup><!--.*?-->|<ex\b[^>]*>.*?</ex>|<[^>]+>)"
    r'|\bChromium\b(?!\s*(?:Authors\b|Projects?\b|open source project\b|'
    r'(?:for |on )?iOS\b|<ph name="END_LINK_CHROMIUM"))',
    re.DOTALL,
)

def brand_message(message):
    body = product.sub(lambda match: match["markup"] or "Tachyon", message[2])
    return message[1] + body + message[3]

try:
    outputs = {branding: (src / branding).read_bytes().decode("utf-8")}
    for key, value in names.items():
        outputs[branding], count = re.subn(
            rf"^{key}=.*$", f"{key}={value}", outputs[branding], flags=re.MULTILINE
        )
        if count != 1:
            sys.exit(f"branding: expected one {key} entry in {src / branding}, found {count}")
    outputs[branding] = outputs[branding].encode("utf-8")

    for file in string_files:
        original = (src / file).read_bytes().decode("utf-8")
        branded = messages.sub(brand_message, original)
        try:
            ElementTree.fromstring(branded)
        except ElementTree.ParseError as exc:
            sys.exit(f"branding: invalid XML in {src / file}: {exc}")
        outputs[Path(file)] = branded.encode("utf-8")

    for path, asset in logos.items():
        outputs[path] = (assets / asset).read_bytes()

    # Check all destinations before making any edits.
    originals = {path: (src / path).read_bytes() for path in outputs}
    for path, data in outputs.items():
        if data != originals[path]:
            (src / path).write_bytes(data)
except (OSError, UnicodeError) as exc:
    sys.exit(f"branding: {exc}")
PY
