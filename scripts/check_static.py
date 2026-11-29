#!/usr/bin/env python3
"""Vérifications statiques de l'app native (utilisées en local et en CI, sans Xcode).

Usage : python3 scripts/check_static.py
Vérifie :
  1. accolades/parenthèses/crochets équilibrés dans chaque fichier Swift
     (hors chaînes et commentaires) ;
  2. project.pbxproj : chaque UUID référencé est défini, et les sources
     listées correspondent exactement aux fichiers .swift sur le disque ;
  3. aucun secret (clé sk-..., clé privée) dans le dépôt.
Exit 0 si tout est OK, 1 sinon.
"""
import io
import os
import re
import sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SWIFT_DIRS = [os.path.join(ROOT, "app-macos", d) for d in ("CoachHLP", "CoachHLPTests", "CoachHLPUITests")]
PBXPROJ = os.path.join(ROOT, "app-macos", "CoachHLP.xcodeproj", "project.pbxproj")


def strip_code(src: str) -> str:
    out = []
    i, n = 0, len(src)
    while i < n:
        c = src[i]
        if c == "/" and i + 1 < n and src[i + 1] == "/":
            j = src.find("\n", i)
            i = n if j == -1 else j
        elif c == "/" and i + 1 < n and src[i + 1] == "*":
            j = src.find("*/", i + 2)
            i = n if j == -1 else j + 2
        elif c == '"':
            if src.startswith('"""', i):
                j = src.find('"""', i + 3)
                i = n if j == -1 else j + 3
            else:
                i += 1
                while i < n:
                    if src[i] == "\\":
                        i += 2
                        continue
                    if src[i] == '"':
                        i += 1
                        break
                    i += 1
        else:
            out.append(c)
            i += 1
    return "".join(out)


def check_swift_balance() -> int:
    errors = 0
    files = []
    for d in SWIFT_DIRS:
        if os.path.isdir(d):
            files += [os.path.join(d, f) for f in sorted(os.listdir(d)) if f.endswith(".swift")]
    for path in files:
        code = strip_code(io.open(path, encoding="utf-8").read())
        for a, b in [("{", "}"), ("(", ")"), ("[", "]")]:
            ca, cb = code.count(a), code.count(b)
            if ca != cb:
                errors += 1
                print(f"  DESEQUILIBRE {os.path.basename(path)}: {a}{b} {ca}/{cb}")
    print(f"  {len(files)} fichiers Swift, accolades/parentheses/crochets: "
          + ("OK" if errors == 0 else f"{errors} erreur(s)"))
    return errors


def check_pbxproj() -> int:
    errors = 0
    src = io.open(PBXPROJ, encoding="utf-8").read()
    defined = set(re.findall(r"^\s*([0-9A-F]{24})\s/\*", src, re.M))
    referenced = set(re.findall(r"([0-9A-F]{24})\s/\*", src))
    missing = referenced - defined
    if missing:
        errors += 1
        print(f"  UUIDs references mais non definis: {sorted(missing)}")
    listed = set(re.findall(r"path = ([A-Za-z0-9_]+\.swift);", src))
    on_disk = set()
    for d in SWIFT_DIRS:
        if os.path.isdir(d):
            on_disk |= set(f for f in os.listdir(d) if f.endswith(".swift"))
    if listed != on_disk:
        errors += 1
        print(f"  pbxproj vs disque: uniquement dans le pbxproj={sorted(listed - on_disk)}, "
              f"uniquement sur disque={sorted(on_disk - listed)}")
    print(f"  pbxproj: {len(defined)} UUID definis, sources listees={len(listed)}, "
          f"fichiers disque={len(on_disk)}: " + ("OK" if errors == 0 else "ERREUR"))
    return errors


def check_secrets() -> int:
    errors = 0
    pattern = re.compile(r"sk-[A-Za-z0-9]{20,}|PRIVATE\x20KEY|BEGIN (RSA|OPENSSH|EC)")
    skip_dirs = {".git", "xcuserdata"}
    for dirpath, dirnames, filenames in os.walk(ROOT):
        dirnames[:] = [d for d in dirnames if d not in skip_dirs]
        for fn in filenames:
            p = os.path.join(dirpath, fn)
            try:
                text = io.open(p, encoding="utf-8", errors="ignore").read()
            except OSError:
                continue
            for m in pattern.finditer(text):
                errors += 1
                print(f"  SECRET potentiel dans {os.path.relpath(p, ROOT)}: {m.group(0)[:12]}...")
    print("  secrets (sk-..., cles privees): " + ("AUCUN" if errors == 0 else f"{errors} trouve(s)"))
    return errors


def main() -> int:
    print("check_static.py — app-macos")
    e = check_swift_balance() + check_pbxproj() + check_secrets()
    print("RESULTAT: " + ("OK" if e == 0 else f"{e} erreur(s)"))
    return 0 if e == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
