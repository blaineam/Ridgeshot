#!/usr/bin/env python3
"""Ridgeshot localization gate.

Fails (exit 1) when any String Catalog shipped by the app, the iMessage
extension or RidgeshotCore is missing a translation, or a translation's
format specifiers disagree with the English source (wrong count or type is
a runtime crash / garbage on device). Also fails when a plain string
literal passed to String(localized:) / Text / Button / Label / ... in a
target's sources is absent from that target's catalog, i.e. it would ship
untranslated (the 1.3.3 regression).

Pure stdlib, no build needed, runs in well under a second.
"""
import glob
import json
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
os.chdir(ROOT)

LANGS = ["de", "es", "fr", "it", "ja", "ko", "pt-BR", "zh-Hans"]
CATALOGS = {
    "app": "Ridgeshot/Resources/Localizable.xcstrings",
    "ext": "RidgeshotMessages/Resources/Localizable.xcstrings",
    "core": "RidgeshotCore/Sources/RidgeshotCore/Resources/Localizable.xcstrings",
}

errors = []

SPEC = re.compile(r"%(?:(\d+)\$)?[-+ 0#]*\d*(?:\.\d+)?(hh|h|ll|l|q|z|t|j)?([@dDiuUxXoOfeEgGcCsSp%])")
KIND = {"@": "obj", "d": "int", "D": "int", "i": "int", "u": "int", "U": "int",
        "x": "int", "X": "int", "o": "int", "O": "int", "c": "int", "C": "int",
        "f": "float", "e": "float", "E": "float", "g": "float", "G": "float",
        "s": "cstr", "S": "cstr", "p": "ptr"}


def specifiers(s):
    """Map argument position -> kind, honouring positional (%2$@) forms."""
    out, seq = {}, 0
    for m in SPEC.finditer(s):
        pos, conv = m.group(1), m.group(3)
        if conv == "%":
            continue
        if pos:
            idx = int(pos)
        else:
            seq += 1
            idx = seq
        out[idx] = KIND[conv]
    return out


def units(loc):
    """Yield (label, stringUnit) for a localization incl. plural/device variations."""
    if "stringUnit" in loc:
        yield "", loc["stringUnit"]
    for vkind, cases in loc.get("variations", {}).items():
        for case, sub in cases.items():
            for label, u in units(sub):
                yield f"{vkind}.{case}{'.' + label if label else ''}", u


def check_catalog(name, path):
    data = json.load(open(path, encoding="utf-8"))
    src_lang = data.get("sourceLanguage", "en")
    strings = data["strings"]
    for key, entry in strings.items():
        if entry.get("shouldTranslate") is False:
            continue
        locs = entry.get("localizations", {})
        src_loc = locs.get(src_lang)
        source_text = key
        if src_loc and "stringUnit" in src_loc:
            source_text = src_loc["stringUnit"].get("value", key)
        src_specs = specifiers(source_text)
        for lang in LANGS:
            loc = locs.get(lang)
            if not loc:
                errors.append(f"[{name}] {lang}: missing translation for {key!r}")
                continue
            found = False
            for label, u in units(loc):
                found = True
                val = u.get("value", "")
                where = f"{lang}{'/' + label if label else ''}"
                if not val.strip():
                    errors.append(f"[{name}] {where}: empty translation for {key!r}")
                elif u.get("state") not in ("translated", None):
                    errors.append(f"[{name}] {where}: state {u.get('state')!r} for {key!r}")
                if specifiers(val) != src_specs and not label:
                    errors.append(f"[{name}] {where}: format specifiers {specifiers(val)} != source {src_specs} for {key!r}")
            if not found:
                errors.append(f"[{name}] {lang}: no string unit for {key!r}")
    return set(strings)


keys = {name: check_catalog(name, path) for name, path in CATALOGS.items()}

# ── Source literals → owning catalog ──────────────────────────────────
# Mirrors project.yml: the extension compiles Shared/, Ridgeshot/Game and
# four shared UI/audio files on top of its own folder.
ext_files = set()
for g in ("RidgeshotMessages/**/*.swift", "Shared/**/*.swift", "Ridgeshot/Game/**/*.swift"):
    ext_files |= set(glob.glob(g, recursive=True))
ext_files |= {"Ridgeshot/UI/MarksmanSceneView.swift", "Ridgeshot/UI/ReticleView.swift",
              "Ridgeshot/UI/RifleControlOverlay.swift", "Ridgeshot/Audio/SFXGenerator.swift"}
app_files = set(glob.glob("Ridgeshot/**/*.swift", recursive=True)) | set(glob.glob("Shared/**/*.swift", recursive=True))
core_files = set(glob.glob("RidgeshotCore/Sources/**/*.swift", recursive=True))

LITERAL = re.compile(
    r'(?:String\(localized:|\b(?:Text|Button|Label|Toggle|Section|Picker|navigationTitle|Link)\()\s*"((?:[^"\\]|\\.)*)"')


def unescape(s):
    return (s.replace('\\"', '"').replace("\\n", "\n").replace("\\t", "\t").replace("\\\\", "\\"))


def literals(path):
    src = open(path, encoding="utf-8").read()
    for m in LITERAL.finditer(src):
        raw = m.group(1)
        if "\\(" in raw or not raw.strip():
            continue  # interpolated keys are rewritten to %@/%lld by the compiler
        yield unescape(raw)


for f in sorted(app_files | ext_files | core_files):
    for key in literals(f):
        if f in core_files:
            if key not in keys["core"]:
                errors.append(f"[core] {f}: {key!r} not in RidgeshotCore catalog")
            continue
        if f in app_files and key not in keys["app"]:
            errors.append(f"[app] {f}: {key!r} not in app catalog")
        if f in ext_files and key not in keys["ext"]:
            errors.append(f"[ext] {f}: {key!r} not in RidgeshotMessages catalog")

total = sum(len(k) for k in keys.values())
if errors:
    for e in errors:
        print("  FAIL " + e)
    print(f"l10n check FAILED: {len(errors)} problem(s) across {total} keys")
    sys.exit(1)
print(f"l10n check passed: {total} keys x {len(LANGS)} languages, specifiers consistent, no uncatalogued literals")
