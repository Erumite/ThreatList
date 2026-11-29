#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ADDON_NAME="ThreatList"
TOC_FILE="${SCRIPT_DIR}/${ADDON_NAME}.toc"

if [[ ! -f "${TOC_FILE}" ]]; then
    echo "Error: ${TOC_FILE} not found." >&2
    exit 1
fi

VERSION="$(awk '/^## Version:/ { sub(/^## Version:[[:space:]]*/, ""); gsub(/\r/, ""); print; exit }' "${TOC_FILE}")"
VERSION="${VERSION:-dev}"

OUT_DIR="${SCRIPT_DIR}/dist"
OUT_ZIP="${OUT_DIR}/${ADDON_NAME}-v${VERSION}.zip"

mkdir -p "${OUT_DIR}"
rm -f "${OUT_ZIP}"

STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "${STAGE_DIR}"' EXIT

ADDON_STAGE="${STAGE_DIR}/${ADDON_NAME}"
mkdir -p "${ADDON_STAGE}/Media"

# Core addon files
FILES=(
    "ThreatList.toc"
    "Core.lua"
    "Threat.lua"
    "Units.lua"
    "UI.lua"
    "Nameplates.lua"
    "Settings.lua"
    "README.md"
)

for f in "${FILES[@]}"; do
    if [[ ! -f "${SCRIPT_DIR}/${f}" ]]; then
        echo "Error: Required file '${f}' is missing." >&2
        exit 1
    fi
    cp "${SCRIPT_DIR}/${f}" "${ADDON_STAGE}/${f}"
done

# Threat icon TGA textures
cp "${SCRIPT_DIR}"/Media/*.tga "${ADDON_STAGE}/Media/"

# Also include a top-level INSTALL.txt so recipients immediately see install steps
cp "${SCRIPT_DIR}/README.md" "${STAGE_DIR}/INSTALL.txt"

if command -v zip >/dev/null 2>&1; then
    (cd "${STAGE_DIR}" && zip -rq "${OUT_ZIP}" "INSTALL.txt" "${ADDON_NAME}")
else
    python3 -c '
import os, sys, zipfile
stage, out_zip = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(out_zip, "w", zipfile.ZIP_DEFLATED) as zf:
    for root, _, files in os.walk(stage):
        for fn in sorted(files):
            full = os.path.join(root, fn)
            zf.write(full, os.path.relpath(full, stage))
' "${STAGE_DIR}" "${OUT_ZIP}"
fi

echo "Packaged: ${OUT_ZIP}"
if command -v unzip >/dev/null 2>&1; then
    unzip -l "${OUT_ZIP}"
fi
