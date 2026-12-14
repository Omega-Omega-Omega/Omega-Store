#!/bin/bash
# Optional argument is a locally built unsigned Store IPA. No network or device access.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/omega-cycle.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
xcrun swiftc "$root/SideStore/Omega/OmegaRenewPolicy.swift" "$root/scripts/omega/TestRenewalCycle.swift" -o "$tmp/cycle"
if [[ $# == 0 ]]; then
    "$tmp/cycle"
    exit
fi
python3 - "$1" "$tmp/package.json" <<'PY'
import hashlib, json, plistlib, sys
from io import BytesIO
from pathlib import Path
from zipfile import ZipFile

ipa = Path(sys.argv[1])
checksum = hashlib.sha256(ipa.read_bytes()).hexdigest()
companion = Path(str(ipa) + ".sha256")
if companion.is_file() and companion.read_text().split()[0].lower() != checksum:
    raise SystemExit("Companion checksum mismatch")
source = "Payload/OmegaStore.app/"
with ZipFile(ipa) as z:
    info = plistlib.loads(z.read(source + "Info.plist"))
    edition = z.read(source + "LocSim.edition").decode()
    paths = {source: z.namelist()}
    for nested, key in [("SideBackup.ipa", "Payload/SideBackup.app/"), ("LocSim.omegapackage", "Payload/StikDebug.app/")]:
        with ZipFile(BytesIO(z.read(source + nested))) as bundle:
            paths[key] = bundle.namelist()
Path(sys.argv[2]).write_text(json.dumps(dict(hash=checksum, version=info["CFBundleShortVersionString"],
    build=info["CFBundleVersion"], edition=edition, contents=paths)))
PY
"$tmp/cycle" "$1" "$tmp/package.json"
