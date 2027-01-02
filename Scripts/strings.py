#!/usr/bin/env python3
"""The Spanish texts of Klift (klift ADR 0077). Standard library only.

    strings.py keys  --derived DIR            every key the compiler found, per catalog, as JSON
    strings.py todo  --derived DIR            the keys with no Spanish yet
    strings.py check --derived DIR CHUNK.json missing, unknown and wrong texts of one file of translations
    strings.py merge --derived DIR            writes the String Catalogs from Localization/*.json

DIR is the -derivedDataPath of a build of the app. Build first: a DerivedData that is new has no left-over keys.
A file of translations is {"app": {"Save": "Guardar"}, "widgets": {}, "shared": {}, "kit": {}, "infoplist": {}}.
`check` wants every key of that file to exist and every key of the Swift files it names in "files" to be in it.
"""
import argparse, json, pathlib, re, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
CATALOGS = {
    "app": "Klift/Localizable.xcstrings",
    "widgets": "KliftWidgets/Localizable.xcstrings",
    "shared": "Shared/Shared.xcstrings",
    "kit": "KliftKit/Sources/KliftKit/Localizable.xcstrings",
    "infoplist": "Klift/InfoPlist.xcstrings",
}
TARGETS = {"Klift.build": "app", "KliftWidgets.build": "widgets", "KliftKit.build": "kit"}
INFOPLIST = ["NSHealthShareUsageDescription", "NSHealthUpdateUsageDescription", "NSLocationWhenInUseUsageDescription"]
SPECIFIER = re.compile(r"%(?:(\d+)\$)?([-+#0]*\d*(?:\.\d+)?(?:hh|h|ll|l|q|z)?[@diuxXfFeEgGcs]|%)")


ENGLISH = {}


def extracted(derived):
    """{catalog: {key: (comment, set of source file names)}}"""
    found = {name: {} for name in CATALOGS}
    files = list(pathlib.Path(derived).rglob("*.stringsdata"))
    if not files:
        sys.exit(f"No .stringsdata in {derived}: build the app with -derivedDataPath there first.")
    for file in files:
        # …/<project>.build/<configuration>/<target>.build/Objects-normal/…: the innermost one is the target.
        targets = [TARGETS[part] for part in file.parts if part in TARGETS]
        if not targets or "KliftUITests.build" in file.parts:
            continue
        data = json.loads(file.read_text())
        source = pathlib.Path(data.get("source", "")).name
        for table, entries in data.get("tables", {}).items():
            catalog = "shared" if table == "Shared" else targets[-1] if table == "Localizable" else None
            for entry in entries if catalog else []:
                comment, sources = found[catalog].get(entry["key"], ("", set()))
                found[catalog][entry["key"]] = (entry.get("comment") or comment, sources | {source})
                # A key that is not the English text (defaultValue) needs its English in the catalog.
                if entry.get("value", entry["key"]) != entry["key"]:
                    ENGLISH[catalog, entry["key"]] = entry["value"]
    for key in INFOPLIST:
        found["infoplist"][key] = ("", {"Info.plist"})
    return found


def translations():
    """All of Localization/*.json together. The same key with two Spanish texts is an error."""
    merged, errors = {name: {} for name in CATALOGS}, []
    for file in sorted((ROOT / "Localization").glob("*.json")):
        for catalog, entries in json.loads(file.read_text()).items():
            if catalog == "files":
                continue
            for key, spanish in entries.items():
                if merged[catalog].setdefault(key, spanish) != spanish:
                    errors.append(f"{file.name}: {catalog} {key!r} has two different Spanish texts")
    return merged, errors


def specifiers(text):
    """The placeholders by position, so Spanish may reorder them with %1$@."""
    result, position = {}, 0
    for match in SPECIFIER.finditer(text):
        if match[2] == "%":
            continue
        position += 1
        result[int(match[1] or position)] = match[2]
    return result


def has_words(key):
    return any(c.isalpha() for c in SPECIFIER.sub("", key))


def check(found, path):
    chunk = json.loads(pathlib.Path(path).read_text())
    names = set(chunk.pop("files", []))
    errors = []
    for catalog, entries in chunk.items():
        for key, spanish in entries.items():
            if key not in found[catalog]:
                errors.append(f"unknown key in {catalog}: {key!r}")
            elif not spanish.strip():
                errors.append(f"empty: {catalog} {key!r}")
            elif catalog != "infoplist" and specifiers(ENGLISH.get((catalog, key), key)) != specifiers(spanish):
                errors.append(f"placeholders differ: {catalog} {key!r} → {spanish!r}")
    everything, clashes = translations()
    for catalog, keys in found.items():
        for key, (_, sources) in keys.items():
            if sources & names and has_words(key) and key not in everything[catalog]:
                errors.append(f"missing in {catalog} ({', '.join(sorted(sources))}): {key!r}")
    return errors + clashes


def merge(found):
    spanish, errors = translations()
    if errors:
        return errors
    for catalog, path in CATALOGS.items():
        strings = {}
        for key, (comment, _) in sorted(found[catalog].items()):
            entry = {"comment": comment} if comment else {}
            localizations = {}
            # The English of an Info.plist text is its value, not its key, so it is kept from the catalog.
            if catalog == "infoplist":
                old = json.loads((ROOT / path).read_text())["strings"].get(key, {})
                localizations = old.get("localizations", {})
            if (catalog, key) in ENGLISH:
                localizations["en"] = {"stringUnit": {"state": "translated", "value": ENGLISH[catalog, key]}}
            if key in spanish[catalog]:
                localizations["es"] = {"stringUnit": {"state": "translated", "value": spanish[catalog][key]}}
            if localizations:
                entry["localizations"] = localizations
            strings[key] = entry
        text = json.dumps({"sourceLanguage": "en", "strings": strings, "version": "1.0"},
                          ensure_ascii=False, indent=2, separators=(",", " : "))
        (ROOT / path).write_text(text + "\n")
    return []


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("command", choices=["keys", "todo", "check", "merge"])
    parser.add_argument("chunk", nargs="?")
    parser.add_argument("--derived", required=True)
    args = parser.parse_intermixed_args()
    found = extracted(args.derived)
    if args.command in ("keys", "todo"):
        spanish = translations()[0]
        out = {c: {k: sorted(s) for k, (_, s) in sorted(keys.items())
                   if args.command == "keys" or (has_words(k) and k not in spanish[c])}
               for c, keys in found.items()}
        print(json.dumps(out, ensure_ascii=False, indent=1))
        return
    if args.command == "check" and not args.chunk:
        parser.error("check needs the file of translations")
    errors = check(found, args.chunk) if args.command == "check" else merge(found)
    print("\n".join(errors) or "OK")
    sys.exit(1 if errors else 0)


main()
