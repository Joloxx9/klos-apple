#!/usr/bin/env bash
# Rebrand the checkout as Kłos (fork/brand.env) before a build. It edits the
# working tree only; never commit the result. Every edit checks that it
# matched, so an upstream change it no longer fits fails the build loudly.
#
#   fork/apply-brand.sh [store|personal]
#
# store     signs with your team: App Group, push and shared keychain on
#           (set DEVELOPMENT_TEAM in the environment)
# personal  unsigned or Personal Team builds: the stripped entitlements
#
# Identifiers the server sees stay Silo's (API, X-Silo-* headers, settings
# keys), so the Kłos apps work with Silo and Kłos servers alike.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
. fork/brand.env
mode=${1:-personal}
case "$mode" in store|personal) ;; *) echo "usage: $0 [store|personal]" >&2; exit 2 ;; esac

if [ -f fork/.applied ]; then
  echo "brand already applied"
  exit 0
fi

edit() {
  local file=$1 code=$2
  perl -0pi -e "BEGIN { \$n = 0 } \$n += ($code); END { exit(\$n ? 0 : 3) }" "$file" \
    || { echo "apply-brand: '$code' matched nothing in $file" >&2; exit 1; }
}
export APP_NAME APP_ID APP_GROUP KEYCHAIN_GROUP

A=iosApp
# App Group and shared keychain group: entitlements, Info.plists, Swift.
for f in $A/*.entitlements $A/TopShelf/*.entitlements $A/NotificationService/*.entitlements; do
  perl -0pi -e 's/group\.org\.siloserver\.silo\b/$ENV{APP_GROUP}/g; s/org\.siloserver\.silo\.shared/$ENV{KEYCHAIN_GROUP}/g' "$f"
done
for f in $A/iosApp/Info.plist $A/iosApp/tvOS-Info.plist $A/macOS-Info.plist $A/TopShelf/Info.plist $A/NotificationService/Info.plist; do
  edit "$f" 's/org\.siloserver\.silo\.shared/$ENV{KEYCHAIN_GROUP}/g'
done
edit $A/iosApp/Shared/SharedStorage.swift 's/"group\.org\.siloserver\.silo"/"$ENV{APP_GROUP}"/g'
edit $A/iosApp/Shared/SharedStorage.swift 's/canonicalAccessGroup = "org\.siloserver\.silo\.shared"/canonicalAccessGroup = "$ENV{KEYCHAIN_GROUP}"/g'
edit $A/iosApp/Notifications/ApplePushRegistration.swift 's/defaultTopic = "org\.siloserver\.silo"/defaultTopic = "$ENV{APP_ID}"/g'

# The name on the Home Screen, the Mac menu bar, and in permission prompts.
for f in $A/iosApp/Info.plist $A/iosApp/tvOS-Info.plist $A/TopShelf/Info.plist $A/NotificationService/Info.plist; do
  edit "$f" 's{(<key>CFBundleDisplayName</key>\s*<string>)Silo(</string>)}{$1$ENV{APP_NAME}$2}g'
done
edit $A/macOS-Info.plist 's{(<key>CFBundleName</key>\s*<string>)[^<]*(</string>)}{$1$ENV{APP_NAME}$2}g'
for f in $A/iosApp/Info.plist $A/iosApp/tvOS-Info.plist $A/macOS-Info.plist; do
  perl -0pi -e 's{(<key>NS\w+UsageDescription</key>\s*<string>)([^<]*)}{my ($k, $v) = ($1, $2); $v =~ s/\bSilo\b/$ENV{APP_NAME}/g; "$k$v"}ge' "$f"
done

# Every translated string: string catalogs are keyed by symbols, so only the
# values change.
python3 - "$APP_NAME" $(find $A -name '*.xcstrings' -not -path '*/Tests/*') <<'PY'
import json, re, sys
name, files = sys.argv[1], sys.argv[2:]
word = re.compile(r'(?<![-\w])Silo(?![-\w])')
for path in files:
    with open(path, encoding='utf-8') as f:
        data = json.load(f)
    count = 0
    def walk(node):
        global count
        if isinstance(node, dict):
            for k, v in node.items():
                if k == 'value' and isinstance(v, str):
                    new = word.sub(name, v)
                    count += new != v
                    node[k] = new
                else:
                    walk(v)
        elif isinstance(node, list):
            for v in node:
                walk(v)
    walk(data)
    with open(path, 'w', encoding='utf-8') as f:
        json.dump(data, f, ensure_ascii=False, indent=2, separators=(',', ' : '))
        f.write('\n')
    print(f'apply-brand: {count} strings in {path}')
PY

# Bundle IDs and entitlements through the upstream override hook.
{
  echo "// Written by fork/apply-brand.sh ($mode). Not committed."
  echo "SILO_IOS_BUNDLE_ID = $APP_ID"
  echo "SILO_TV_BUNDLE_ID = $APP_ID"
  echo "SILO_MAC_BUNDLE_ID = $APP_ID"
  echo "SILO_TOPSHELF_BUNDLE_ID = $APP_ID.topshelf"
  echo "SILO_NOTIFICATION_SERVICE_BUNDLE_ID = $APP_ID.NotificationService"
  echo "SILO_DOWNLOADS_ACTIVITY_BUNDLE_ID = $APP_ID.DownloadsActivity"
  if [ "$mode" = personal ]; then
    echo "SILO_IOS_ENTITLEMENTS = Silo.personal.entitlements"
    echo "SILO_NOTIFICATION_SERVICE_ENTITLEMENTS = NotificationService/NotificationService.personal.entitlements"
    echo "SILO_TV_ENTITLEMENTS = SiloTV.personal.entitlements"
    echo "SILO_TOPSHELF_ENTITLEMENTS = TopShelf/TopShelf.personal.entitlements"
    echo "SILO_MAC_ENTITLEMENTS = SiloMac.personal.entitlements"
    echo "SILO_USER_INDEPENDENT_KEYCHAIN = NO"
  fi
  if [ -n "${DEVELOPMENT_TEAM:-}" ]; then
    echo "DEVELOPMENT_TEAM = $DEVELOPMENT_TEAM"
  fi
} > $A/Signing/Local.xcconfig

# In-app mark and wordmark: PNGs replace upstream's SVGs.
cat_dir=$A/iosApp/Assets.xcassets
rm -f "$cat_dir/SiloMark.imageset/"*.svg "$cat_dir/SiloWordmark.imageset/"*.svg
for set in SiloMark:klos-mark SiloWordmark:klos-wordmark; do
  name=${set%%:*} file=${set#*:}
  cat > "$cat_dir/$name.imageset/Contents.json" <<JSON
{
  "images" : [
    { "filename" : "$file.png", "idiom" : "universal", "scale" : "1x" },
    { "filename" : "$file@2x.png", "idiom" : "universal", "scale" : "2x" },
    { "idiom" : "universal", "scale" : "3x" }
  ],
  "info" : { "author" : "xcode", "version" : 1 },
  "properties" : { "template-rendering-intent" : "original" }
}
JSON
done

# The Kłos splash replaces upstream's. Stop when the call site changed.
grep -q 'StartupSplashView {' $A/iosApp/ContentView.swift \
  || { echo "apply-brand: ContentView no longer calls StartupSplashView { }; check fork/overlay splash" >&2; exit 1; }

# Icons, Top Shelf images, logos and the splash.
cp -R fork/overlay/. .

touch fork/.applied
echo "applied brand $APP_NAME ($APP_ID, $mode)"
