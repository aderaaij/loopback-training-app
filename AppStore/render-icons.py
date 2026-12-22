#!/usr/bin/env python3
"""Draws the app icons an athlete can choose, one set per theme, from the
colours in OpenHealthSync/DesignSystem/Palettes.swift and the mark in
Logo.svg. Needs rsvg-convert (Homebrew: librsvg) and macOS's sips.

The icon the app comes with, AppIcon, is not drawn here and stays as it is.
Run it from anywhere after changing a theme's icon colours. A new theme's set
also goes in ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES in the project.
"""
import json, pathlib, re, subprocess, tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent / "OpenHealthSync"
ASSETS = ROOT / "Assets.xcassets"
MARK = re.search(r' d="([^"]+)"', (ASSETS / "Logo.imageset/Logo.svg").read_text()).group(1)
SOURCE = (ROOT / "DesignSystem/Palettes.swift").read_text()


def colours(name):
    body = SOURCE.split(f"var {name}: LBIconColors {{")[1].split("\n    }\n")[0]
    found = re.findall(r"case \.(\w+): LBIconColors\(top: 0x(\w+), bottom: 0x(\w+), mark: 0x(\w+)\)", body)
    return {theme: rest for theme, *rest in found}


def draw(path, top, bottom, mark):
    svg = f"""<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024">
<linearGradient id="g" x2="0" y2="1"><stop stop-color="#{top}"/><stop offset="1" stop-color="#{bottom}"/></linearGradient>
<rect width="1024" height="1024" fill="url(#g)"/>
<path transform="translate(183 365) scale(.85) translate(-125 -127)" d="{MARK}" fill="#{mark}"/></svg>"""
    with tempfile.TemporaryDirectory() as folder:
        work = pathlib.Path(folder)
        (work / "icon.svg").write_text(svg)
        subprocess.run(["rsvg-convert", work / "icon.svg", "-o", work / "icon.png"], check=True)
        # By way of a bitmap, which drops the alpha channel an icon may not have.
        subprocess.run(["sips", "-s", "format", "bmp", work / "icon.png", "--out", work / "icon.bmp"], check=True, capture_output=True)
        subprocess.run(["sips", "-s", "format", "png", work / "icon.bmp", "--out", path], check=True, capture_output=True)


dark, light = colours("darkIcon"), colours("lightIcon")
for theme in dark:
    folder = ASSETS / f"AppIcon-{theme}.appiconset"
    folder.mkdir(exist_ok=True)
    draw(folder / "light.png", *light[theme])
    draw(folder / "dark.png", *dark[theme])
    # Tinted, iOS colours it itself and goes by how light each part is.
    draw(folder / "tinted.png", "262626", "101010", "F2F2F2")
    images = [{"filename": "light.png"}]
    images += [{"appearances": [{"appearance": "luminosity", "value": v}], "filename": f"{v}.png"} for v in ("dark", "tinted")]
    for image in images:
        image.update(idiom="universal", platform="ios", size="1024x1024")
    (folder / "Contents.json").write_text(
        json.dumps({"images": images, "info": {"author": "xcode", "version": 1}}, indent=2) + "\n")
    print(folder.name)
