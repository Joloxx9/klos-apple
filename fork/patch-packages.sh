#!/usr/bin/env bash
# Resolves the Swift packages and, on Xcode older than 27, rewrites the few
# Swift 6.3-only constructs in them so the hosted macOS runners (newest Xcode
# 26.x) can build. Usage: fork/patch-packages.sh <source-packages-dir>
# (pass the same directory to the build as -clonedSourcePackagesDirPath or
# SILO_SOURCE_PACKAGES_PATH).
set -euo pipefail
cd "$(dirname "$0")/.."
SP="$(mkdir -p "$1" && cd "$1" && pwd)"
major="$(xcodebuild -version | awk 'NR==1{split($2,v,"."); print v[1]}')"
xcodebuild -resolvePackageDependencies -project iosApp/Silo.xcodeproj -scheme Silo \
  -disableAutomaticPackageResolution -onlyUsePackageVersionsFromResolvedFile \
  -clonedSourcePackagesDirPath "$SP"
if [ "$major" -ge 27 ]; then
  echo "Xcode $major: no package patches needed"
  exit 0
fi
roots=("$SP/checkouts")
# `{ defer { $0 = x }; return $0 }`: Swift < 6.3 rejects $0 inside defer.
# (BSD grep: -Z means decompress, so the list is newline separated.)
grep -rl --include='*.swift' -E 'defer \{ \$0 = ' "${roots[@]}" | while IFS= read -r f; do
  chmod u+w "$f"
  perl -0pi -e 's/\{ defer \{ \$0 = ([^}]*?) \}; return \$0 \}/{ state in defer { state = $1 }; return state }/g' "$f"
  echo "patched $f"
done
if grep -rn --include='*.swift' -E 'defer \{ \$0 = ' "${roots[@]}"; then
  echo "unpatched \$0-in-defer constructs remain" >&2
  exit 1
fi
