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

# Swift 6.2 / iOS 26 SDK spots in AetherEngine: an expression too slow to
# type-check, an ambiguous Data.init, and a shorthand `if let` that resolves
# to the tuple being declared. Each is rewritten only where it still appears.
patch_literal() { # file, perl substitution
  local f="$1" expr="$2"
  [ -f "$f" ] || return 0
  chmod u+w "$f"
  if perl -0pi -e "\$n += $expr; END { exit(\$n ? 0 : 3) }" "$f"; then
    echo "patched $f"
  else
    echo "pattern not found (fine if upstream changed it): $f"
  fi
}
AE="$SP/checkouts/AetherEngine/Sources/AetherEngine"
patch_literal "$AE/Diagnostics/PerFrameBenchmark.swift" \
  's/let rbsp: \[UInt8\] = \[137, 24\] \+ \[UInt8\]\(hdr10\.masteringDisplay \?\? Data\(\)\) \+ \[144, 4\] \+ \[UInt8\]\(hdr10\.contentLightLevel \?\? Data\(\)\) \+ \[0x80\]/var rbsp: [UInt8] = [137, 24]; rbsp += [UInt8](hdr10.masteringDisplay ?? Data()); rbsp += [144, 4]; rbsp += [UInt8](hdr10.contentLightLevel ?? Data()); rbsp.append(0x80)/'
patch_literal "$AE/Diagnostics/PerFrameBenchmark.swift" \
  's/return nals\.flatMap \{ n in \[UInt8\(\(n\.count >> 24\) & 0xFF\), UInt8\(\(n\.count >> 16\) & 0xFF\), UInt8\(\(n\.count >> 8\) & 0xFF\), UInt8\(n\.count & 0xFF\)\] \+ n \}/var out: [UInt8] = []; for n in nals { let c = n.count; out.append(UInt8((c >> 24) & 0xFF)); out.append(UInt8((c >> 16) & 0xFF)); out.append(UInt8((c >> 8) & 0xFF)); out.append(UInt8(c & 0xFF)); out += n }; return out/'
patch_literal "$AE/IO/DASH/DASHVirtualMP4Reader.swift" \
  's/fetchRange\(offset: offset, length: length, stop: stop\)\.map\(Data\.init\)/fetchRange(offset: offset, length: length, stop: stop).map { Data(\$0) }/'
patch_literal "$AE/IO/HLSIngest/PersistentHTTP1Transport.swift" \
  's/if let task \{ return \(task, false\) \}/if let task = self.task { return (task, false) }/'
patch_literal "$AE/Diagnostics/PerFrameBenchmark.swift" \
  's/let s = steps\.map \{ \$0\[keyPath: kp\] \}\.sorted\(\); return/var s: [Double] = []; for x in steps { s.append(x[keyPath: kp]) }; s.sort(); return/'

# Xcode 26's type checker gives up on two long SwiftUI modifier chains in the
# app (ItemDetailView, TVHomeCustomizeOverlay) that Xcode 27 handles. Raise its
# scope limit for the app targets instead of rewriting upstream files.
echo 'OTHER_SWIFT_FLAGS = $(inherited) -Xfrontend -solver-scope-threshold=8388608' >> iosApp/Signing/Local.xcconfig
echo "raised the Swift solver scope threshold"
