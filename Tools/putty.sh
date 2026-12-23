#!/bin/bash
# Optional, pinned native PuTTY helpers for BuTTY. No Homebrew installation needed.
# Usage: bash Tools/putty.sh
# Output: .build/putty/{plink,puttygen,pscp,psftp,LICENCE}
# Only version queries (-V) are run; no keys or network sessions are opened.
set -euo pipefail
umask 022

readonly VERSION='0.85'
readonly BOTTLE_SHA256='7926b63799e359c16920b4adc709349d7643f0e3c3d8a5b5593272df227646e7'
readonly FORMULA_URL='https://raw.githubusercontent.com/Homebrew/homebrew-core/42a0bbc7c2f7d0cf3c738f48bf5dc0244260dde6/Formula/p/putty.rb'
readonly BOTTLE_URL="https://ghcr.io/v2/homebrew/core/putty/blobs/sha256:${BOTTLE_SHA256}"
readonly TOKEN_URL='https://ghcr.io/token?service=ghcr.io&scope=repository%3Ahomebrew%2Fcore%2Fputty%3Apull'
readonly PROJECT_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
readonly BUILD_ROOT="${PROJECT_ROOT}/.build"
readonly DESTINATION="${BUILD_ROOT}/putty"

fail() { printf 'PuTTY tools: %s\n' "$*" >&2; exit 1; }
info() { printf 'PuTTY tools: %s\n' "$*"; }

[[ $# -eq 0 ]] || fail 'Usage: bash Tools/putty.sh (no arguments).'
[[ "$(/usr/bin/uname -s)" == Darwin && "$(/usr/bin/uname -m)" == arm64 ]] ||
    fail 'This optional bundle requires native Apple Silicon macOS (arm64).'
for tool in /usr/bin/curl /usr/bin/tar /usr/bin/shasum /usr/bin/otool /usr/bin/lipo /usr/bin/python3; do
    [[ -x "$tool" ]] || fail "Required developer/system tool is unavailable: ${tool}"
done

# Keep temporary files and the final bundle within this project. Do not follow a
# substituted build-directory symlink into another location.
[[ ! -L "$BUILD_ROOT" && ! -L "$DESTINATION" ]] || fail '.build and .build/putty must not be symbolic links.'
[[ ! -e "$DESTINATION" || -d "$DESTINATION" ]] || fail '.build/putty exists but is not a directory.'
mkdir -p -- "$BUILD_ROOT"
WORK="$(/usr/bin/mktemp -d "${BUILD_ROOT}/.putty-stage.XXXXXXXX")"
readonly WORK
trap 'rm -rf -- "$WORK"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir -- "$WORK/output"

curl_https() {
    /usr/bin/curl -q --fail --silent --show-error --location \
        --proto '=https' --proto-redir '=https' --tlsv1.2 \
        --connect-timeout 10 --max-time 60 "$@"
}

info "Confirming pinned PuTTY ${VERSION} against the pinned official Homebrew formula…"
curl_https --output "$WORK/formula.rb" "$FORMULA_URL" ||
    fail 'Cannot fetch the pinned official formula. Nothing was installed; run again with network access.'

# Parse metadata only; never execute the downloaded Ruby formula. Refuse an
# upstream update until the version and digest pins have been reviewed together.
/usr/bin/python3 - "$WORK/formula.rb" "$VERSION" "$BOTTLE_SHA256" <<'PY'
import pathlib
import re
import sys

formula = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
version, digest = sys.argv[2:]
source = re.search(r'^\s*url\s+"([^"]+)"\s*$', formula, re.MULTILINE)
bottle_block = re.search(r'^  bottle do\n(.*?)^  end\s*$', formula, re.MULTILINE | re.DOTALL)
bottle = re.search(r'^\s*sha256\s+cellar:\s*:any,\s*arm64_sonoma:\s*"([0-9a-f]{64})"\s*$',
                   bottle_block.group(1) if bottle_block else "", re.MULTILINE)
expected_source = f"https://the.earth.li/~sgtatham/putty/{version}/putty-{version}.tar.gz"
if source is None or source.group(1) != expected_source or bottle is None or bottle.group(1) != digest:
    sys.exit("PuTTY tools: Pinned official formula does not match the reviewed version/digest pins. "
             "Review Tools/putty.sh before updating; no fallback download will be used.")
PY

info 'Downloading the verified ARM64 Sonoma bottle from Homebrew’s registry…'
# This is an anonymous, read-only token for a public registry, kept in memory.
TOKEN="$(curl_https "$TOKEN_URL" | /usr/bin/python3 -c 'import json,sys; d=json.load(sys.stdin); t=d.get("token") or d.get("access_token"); isinstance(t,str) and t or sys.exit("Missing public registry token"); print(t)')" ||
    fail 'Cannot obtain the public registry download token.'
[[ -n "$TOKEN" && "$TOKEN" != *$'\n'* && "$TOKEN" != *$'\r'* ]] || fail 'Invalid public registry token.'
curl_https --header "Authorization: Bearer ${TOKEN}" --output "$WORK/bottle.tar.gz" "$BOTTLE_URL" ||
    fail 'The verified Homebrew bottle could not be downloaded.'
unset TOKEN
ACTUAL_SHA256="$(/usr/bin/shasum -a 256 "$WORK/bottle.tar.gz" | /usr/bin/awk '{print $1}')"
[[ "$ACTUAL_SHA256" == "$BOTTLE_SHA256" ]] || fail 'Bottle SHA-256 mismatch. The archive will not be extracted.'

info 'Extracting only plink, puttygen and the redistribution licence…'
/usr/bin/tar -tzf "$WORK/bottle.tar.gz" > "$WORK/members.txt"
readonly PREFIX="putty/${VERSION}"
for binary in plink puttygen pscp psftp; do
    member="${PREFIX}/bin/${binary}"
    /usr/bin/grep -Fxq -- "$member" "$WORK/members.txt" || fail "Expected archive member is missing: ${member}"
    /usr/bin/tar -xOzf "$WORK/bottle.tar.gz" "$member" > "$WORK/output/$binary"
    [[ -s "$WORK/output/$binary" ]] || fail "Archive member is empty: ${binary}"
    chmod 755 "$WORK/output/$binary"
done

license_member=''
for candidate in "${PREFIX}/LICENCE" "${PREFIX}/LICENSE" "${PREFIX}/share/doc/putty/LICENCE" "${PREFIX}/share/doc/putty/LICENSE"; do
    if /usr/bin/grep -Fxq -- "$candidate" "$WORK/members.txt"; then
        license_member="$candidate"
        break
    fi
done
[[ -n "$license_member" ]] || fail 'The bottle does not contain the expected upstream licence; distribution was stopped.'
/usr/bin/tar -xOzf "$WORK/bottle.tar.gz" "$license_member" > "$WORK/output/LICENCE"
[[ -s "$WORK/output/LICENCE" ]] || fail 'The upstream licence is empty.'
/usr/bin/grep -Fq 'Permission is hereby granted' "$WORK/output/LICENCE" || fail 'Unexpected licence contents.'
chmod 644 "$WORK/output/LICENCE"

info 'Checking architecture and runtime library dependencies before execution…'
for binary in plink puttygen pscp psftp; do
    path="$WORK/output/$binary"
    [[ "$(/usr/bin/lipo -archs "$path")" == arm64 ]] || fail "${binary} is not a thin native arm64 executable."
    /usr/bin/otool -L "$path" > "$WORK/${binary}.libraries"
    /usr/bin/python3 - "$WORK/${binary}.libraries" "$binary" <<'PY'
import pathlib
import sys

lines = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8").splitlines()[1:]
dependencies = [line.strip().split(" (", 1)[0] for line in lines if line.strip()]
if not dependencies:
    sys.exit(f"PuTTY tools: No runtime library information was found for {sys.argv[2]}.")
unsupported = [path for path in dependencies
               if not (path.startswith("/usr/lib/") or path.startswith("/System/Library/"))]
if unsupported:
    sys.exit(f"PuTTY tools: {sys.argv[2]} requires non-system libraries; refusing to bundle:\n" +
             "\n".join(unsupported))
print(f"PuTTY tools: {sys.argv[2]} uses only macOS system libraries.")
PY
done

info 'Checking version output (-V only)…'
for binary in plink puttygen pscp psftp; do
    "$WORK/output/$binary" -V > "$WORK/${binary}.version" 2>&1 || fail "${binary} -V failed."
    /usr/bin/grep -Fq "${binary}: Release ${VERSION}" "$WORK/${binary}.version" || fail "Unexpected ${binary} version output."
    /bin/cat "$WORK/${binary}.version"
done

# Publish only after every check has passed. An existing bundle is retained until
# this point and restored if moving the new bundle fails.
if [[ -d "$DESTINATION" ]]; then
    mv -- "$DESTINATION" "$WORK/previous"
fi
if ! mv -- "$WORK/output" "$DESTINATION"; then
    if [[ -d "$WORK/previous" ]]; then mv -- "$WORK/previous" "$DESTINATION"; fi
    fail 'Could not publish the validated tools.'
fi
info "Ready: ${DESTINATION}/{plink,puttygen,pscp,psftp,LICENCE}"
info 'Include LICENCE with these helpers when redistributing BuTTY.'
