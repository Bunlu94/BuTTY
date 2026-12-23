#!/bin/bash
# Internal helper for build.sh --update. Only the disposable staged bundle is consumed.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 2 ]] || { echo "Usage: update.sh STAGED_APP EXISTING_APP" >&2; exit 2; }
staged=$1
installed=$2
reject() { echo "$1" >&2; exit 1; }

for app in "$staged" "$installed"; do
    [[ "$app" == /*/BuTTY.app && -d "$app" && ! -L "$app" ]] ||
        reject "Mevcut BuTTY.app bulunamadı veya yol bir bağlantı. İkinci kopya oluşturulmadı."
    info="$app/Contents/Info.plist"
    [[ "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$info")" == app.butty.mac &&
       "$(/usr/bin/plutil -extract CFBundleExecutable raw "$info")" == BuTTY &&
       -x "$app/Contents/MacOS/BuTTY" ]] || reject "Bu paket BuTTY değil."
    /usr/bin/codesign --verify --strict --deep "$app"
done
[[ ! "$staged" -ef "$installed" ]] || reject "Derleme ve kurulum yolları aynı olamaz."

# RENAME_SWAP exchanges the two directories atomically on the same filesystem.
# If it fails, the installation has never moved. No persistent backup app is created.
/usr/bin/swift -module-cache-path "$PWD/.build/cache" - "$staged" "$installed" <<'SWIFT'
import AppKit
import Darwin

let staged = CommandLine.arguments[1]
let installed = CommandLine.arguments[2]
let destination = URL(fileURLWithPath: installed).resolvingSymlinksInPath().path
let instances = NSRunningApplication.runningApplications(withBundleIdentifier: "app.butty.mac")
if instances.contains(where: { $0.bundleURL?.resolvingSymlinksInPath().path == destination }) {
    fputs("BuTTY açık. Oturumlarını bitirip uygulamadan çıktıktan sonra güncellemeyi tekrar çalıştır.\n", stderr)
    exit(1)
}
guard renamex_np(staged, installed, UInt32(RENAME_SWAP)) == 0 else {
    perror("BuTTY güncellenemedi")
    exit(1)
}
SWIFT

# The old, verified installation is now at the disposable build path.
/bin/rm -rf "$staged"
echo "Güncellendi: $installed"
