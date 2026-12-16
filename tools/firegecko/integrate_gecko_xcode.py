#!/usr/bin/env python3
"""Adds the Gecko engine to Firefox iOS's Client.xcodeproj (idempotent).

- app/GeckoEngine/*.swift compiled into the Client target
- prebuilt GeckoView.framework (build/gecko-frameworks, made by
  tools/firegecko/build-gecko-frameworks.sh) linked and embedded
- prebuilt Helper.appex (Gecko content / GPU processes) copied into PlugIns

Plain text edits on purpose: pbxproj libraries drop objects whose ids are not
hex, and Firefox's project has some. Re-run after updating app/ from upstream.
"""
import hashlib
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
PROJECT = os.path.join(ROOT, "app/firefox-ios/Client.xcodeproj/project.pbxproj")
SOURCES_DIR = os.path.join(ROOT, "app/GeckoEngine")
MARK = "FireGecko"
PREBUILT = "$(PROJECT_DIR)/../../build/gecko-frameworks"


def oid(name):
    return hashlib.sha1(f"{MARK}:{name}".encode()).hexdigest()[:24].upper()


def insert_in_section(text, section, entries):
    end = f"/* End {section} section */"
    if end not in text:
        sys.exit(f"missing section {section}")
    return text.replace(end, "".join(entries) + end, 1)


def append_to_list(text, owner_id, key, items):
    pattern = re.compile(
        r"(\t\t" + owner_id + r"(?: /\*[^\n]*?\*/)? = \{.*?" + key + r" = \(\n)(.*?)(\t*\);)", re.S
    )
    match = pattern.search(text)
    if not match:
        sys.exit(f"no {key} list in {owner_id}")
    added = "".join(f"\t\t\t\t{item},\n" for item in items)
    return text[: match.end(2)] + added + text[match.end(2):]


def block_id(text, isa, name, within=None):
    scope = within if within is not None else text
    match = re.search(r"(\w{24}) /\* " + re.escape(name) + r" \*/ = \{\s*isa = " + isa + ";", scope)
    if not match:
        sys.exit(f"no {isa} {name}")
    return match.group(1)


def file_type(name):
    return "sourcecode.c.objc" if name.endswith(".m") else "sourcecode.swift"


def swift_sources():
    found = []
    for directory, _, files in os.walk(SOURCES_DIR):
        for f in files:
            if f.endswith(".swift") or f.endswith(".m"):
                found.append(os.path.relpath(os.path.join(directory, f), SOURCES_DIR))
    return sorted(found)


text = open(PROJECT).read()
if oid("group") in text:
    target = re.search(r"(\w{24}) /\* Client \*/ = \{\s*isa = PBXNativeTarget;.*?\n\t\t\};", text, re.S)
    sources_phase = re.search(r"(\w{24}) /\* Sources \*/", re.search(r"buildPhases = \((.*?)\);", target.group(0), re.S).group(1)).group(1)
    added = []
    for rel in swift_sources():
        name = os.path.basename(rel)
        ref, build = oid(f"ref:{rel}"), oid(f"build:{rel}")
        if ref in text:
            continue
        text = insert_in_section(text, "PBXFileReference", [
            f'\t\t{ref} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = {file_type(name)}; '
            f'name = "{name}"; path = "../GeckoEngine/{rel}"; sourceTree = SOURCE_ROOT; }};\n'])
        text = insert_in_section(text, "PBXBuildFile", [
            f"\t\t{build} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {ref} /* {name} */; }};\n"])
        text = append_to_list(text, oid("group"), "children", [f"{ref} /* {name} */"])
        text = append_to_list(text, sources_phase, "files", [f"{build} /* {name} in Sources */"])
        added.append(rel)
    open(PROJECT, "w").write(text)
    print("Client.xcodeproj already integrated; added:", ", ".join(added) or "nothing")
    sys.exit(0)

target = re.search(r"(\w{24}) /\* Client \*/ = \{\s*isa = PBXNativeTarget;.*?\n\t\t\};", text, re.S)
target_id, target_block = target.group(1), target.group(0)
phases = re.search(r"buildPhases = \((.*?)\);", target_block, re.S).group(1)
config_list = re.search(r"buildConfigurationList = (\w{24})", target_block).group(1)


def phase_id(name):
    match = re.search(r"(\w{24}) /\* " + re.escape(name) + r" \*/", phases)
    if not match:
        sys.exit(f"Client has no {name} phase")
    return match.group(1)


sources_phase = phase_id("Sources")
frameworks_phase = phase_id("Frameworks")
embed_phase = phase_id("Copy Frameworks")
main_group = re.search(r"mainGroup = (\w{24})", text).group(1)

file_refs, build_files, group_children, source_items = [], [], [], []
for rel in swift_sources():
    name = os.path.basename(rel)
    ref, build = oid(f"ref:{rel}"), oid(f"build:{rel}")
    file_refs.append(
        f'\t\t{ref} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = {file_type(name)}; '
        f'name = "{name}"; path = "../GeckoEngine/{rel}"; sourceTree = SOURCE_ROOT; }};\n'
    )
    build_files.append(f"\t\t{build} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {ref} /* {name} */; }};\n")
    group_children.append(f"{ref} /* {name} */")
    source_items.append(f"{build} /* {name} in Sources */")

fw_ref, fw_link, fw_embed = oid("ref:GeckoView.framework"), oid("link:GeckoView"), oid("embed:GeckoView")
file_refs.append(
    f'\t\t{fw_ref} /* GeckoView.framework */ = {{isa = PBXFileReference; lastKnownFileType = wrapper.framework; '
    f'name = GeckoView.framework; path = "../../build/gecko-frameworks/GeckoView.framework"; sourceTree = SOURCE_ROOT; }};\n'
)
build_files.append(f"\t\t{fw_link} /* GeckoView.framework in Frameworks */ = {{isa = PBXBuildFile; fileRef = {fw_ref} /* GeckoView.framework */; }};\n")
build_files.append(
    f"\t\t{fw_embed} /* GeckoView.framework in Copy Frameworks */ = {{isa = PBXBuildFile; fileRef = {fw_ref} /* GeckoView.framework */; "
    f"settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};\n"
)
group_children.append(f"{fw_ref} /* GeckoView.framework */")

group = oid("group")
group_entry = (
    f"\t\t{group} /* GeckoEngine */ = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n"
    + "".join(f"\t\t\t\t{c},\n" for c in group_children)
    + '\t\t\t);\n\t\t\tname = GeckoEngine;\n\t\t\tsourceTree = "<group>";\n\t\t};\n'
)

script = oid("script:helper")
shell = (
    # Gecko looks the helper up as "Reynard Helper.appex" (patches/ipc/glue/NSExtensionUtils.mm).
    'set -e\\nSRC=\\"${PROJECT_DIR}/../../build/gecko-frameworks/Reynard Helper.appex\\"\\n'
    'DST=\\"${TARGET_BUILD_DIR}/${PLUGINS_FOLDER_PATH}\\"\\n'
    'mkdir -p \\"$DST\\"\\nrm -rf \\"$DST/Reynard Helper.appex\\"\\ncp -R \\"$SRC\\" \\"$DST/\\"\\n'
)
script_entry = (
    f"\t\t{script} /* Embed Gecko Helper */ = {{\n\t\t\tisa = PBXShellScriptBuildPhase;\n"
    "\t\t\talwaysOutOfDate = 1;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n\t\t\t);\n"
    "\t\t\tinputPaths = (\n\t\t\t);\n\t\t\tname = \"Embed Gecko Helper\";\n\t\t\toutputPaths = (\n\t\t\t);\n"
    "\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t\tshellPath = /bin/sh;\n"
    f'\t\t\tshellScript = "{shell}";\n\t\t}};\n'
)

text = insert_in_section(text, "PBXBuildFile", build_files)
text = insert_in_section(text, "PBXFileReference", file_refs)
text = insert_in_section(text, "PBXGroup", [group_entry])
text = insert_in_section(text, "PBXShellScriptBuildPhase", [script_entry])
text = append_to_list(text, main_group, "children", [f"{group} /* GeckoEngine */"])
text = append_to_list(text, sources_phase, "files", source_items)
text = append_to_list(text, frameworks_phase, "files", [f"{fw_link} /* GeckoView.framework in Frameworks */"])
text = append_to_list(text, embed_phase, "files", [f"{fw_embed} /* GeckoView.framework in Copy Frameworks */"])
text = append_to_list(text, target_id, "buildPhases", [f"{script} /* Embed Gecko Helper */"])

copy_gecko = oid("script:copy-gecko")
copy_entry = (
    f"\t\t{copy_gecko} /* Copy Gecko Stuff */ = {{\n\t\t\tisa = PBXShellScriptBuildPhase;\n"
    "\t\t\talwaysOutOfDate = 1;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n\t\t\t);\n"
    "\t\t\tinputPaths = (\n\t\t\t);\n\t\t\tname = \"Copy Gecko Stuff\";\n\t\t\toutputPaths = (\n\t\t\t);\n"
    "\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t\tshellPath = /bin/sh;\n"
    '\t\t\tshellScript = "sh \\"${PROJECT_DIR}/../../browser/Scripts/AddGecko.sh\\"\\n";\n\t\t};\n'
)
text = insert_in_section(text, "PBXShellScriptBuildPhase", [copy_entry])
text = append_to_list(text, target_id, "buildPhases", [f"{copy_gecko} /* Copy Gecko Stuff */"])

GECKO_LDFLAGS = [
    '"$(GECKO_DIST)/bin/XUL"', '"-lmozglue"', '"-lnss3"', '"-lfreebl3"',
    '"-lsoftokn3"', '"-llgpllibs"', '"-lmozavcodec"',
]
SETTINGS = (
    '\t\t\t\tGECKO_SRC = "$(PROJECT_DIR)/../../engine/firefox";\n'
    '\t\t\t\tGECKO_BROWSER = "$(PROJECT_DIR)/../../browser";\n'
    '\t\t\t\tGECKO_DIST = "$(GECKO_SRC)/obj-aarch64-apple-ios/dist";\n'
    f'\t\t\t\tFRAMEWORK_SEARCH_PATHS = ("$(inherited)", "{PREBUILT}", );\n'
    # GeckoView.swiftmodule carries Reynard's bridging header, so its headers must resolve too.
    '\t\t\t\tHEADER_SEARCH_PATHS = ("$(inherited)", "$(GECKO_DIST)/include", "$(GECKO_DIST)/include/GeckoView", '
    '"$(GECKO_BROWSER)/GeckoView", "$(GECKO_BROWSER)/GeckoView/Runtime", "$(GECKO_BROWSER)/GeckoView/Support", '
    '"$(GECKO_BROWSER)/Helper", "$(GECKO_BROWSER)/Reynard/Bridging", "$(GECKO_BROWSER)/Reynard/JIT", '
    '"$(GECKO_BROWSER)/Reynard/JIT/RPPairing", "$(GECKO_BROWSER)/Reynard/Shared", );\n'
    '\t\t\t\tLIBRARY_SEARCH_PATHS = ("$(inherited)", "$(GECKO_DIST)/bin", );\n'
)

configs = re.search(
    r"\t\t" + config_list + r" /\*.*?\*/ = \{.*?buildConfigurations = \((.*?)\);", text, re.S
).group(1)
for config in re.findall(r"(\w{24}) /\*", configs):
    head = re.compile(r"(\t\t" + config + r" /\*[^\n]*?\*/ = \{\n\t\t\tisa = XCBuildConfiguration;\n(?:[^\n]*\n)*?\t\t\tbuildSettings = \{\n)")
    match = head.search(text)
    if not match:
        sys.exit(f"no buildSettings for {config}")
    end = text.index("\n\t\t\t};", match.end())
    settings = text[match.end():end]
    for key in ("FRAMEWORK_SEARCH_PATHS", "HEADER_SEARCH_PATHS", "LIBRARY_SEARCH_PATHS"):
        settings = re.sub(r"\t\t\t\t" + key + r" = (\([^;]*?\)|[^;\n]*);\n", "", settings, flags=re.S)
    ldflags = re.search(r"\t\t\t\tOTHER_LDFLAGS = \(\n(.*?)\t\t\t\t\);\n", settings, re.S)
    if ldflags:
        added = "".join(f"\t\t\t\t\t{flag},\n" for flag in GECKO_LDFLAGS)
        settings = settings[: ldflags.end(1)] + added + settings[ldflags.end(1):]
        extra = SETTINGS
    else:
        extra = SETTINGS + '\t\t\t\tOTHER_LDFLAGS = ("$(inherited)", ' + ", ".join(GECKO_LDFLAGS) + ", );\n"
    text = text[: match.end()] + extra + settings + text[end:]

open(PROJECT, "w").write(text)
print(f"Client.xcodeproj: {len(swift_files)} Gecko sources, GeckoView.framework, Helper.appex")
