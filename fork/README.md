# Kłos for iPhone, iPad, Apple TV and Mac

Upstream: [Silo-Server/silo-apple](https://github.com/Silo-Server/silo-apple),
merged into `main` through pull requests from the `upstream` branch
(`Joloxx9/klos-sync`).

`fork/apply-brand.sh [personal|store]` rebrands the tree at build time: name
Kłos, bundle ID `com.joloxx9.klos`, App Group, keychain group, push topic,
icons (iOS, macOS, tvOS layers and Top Shelf), mark, wordmark, splash and every
translated "Silo". Never commit the branded tree. `.github/workflows/klos-apps.yml`
builds personal (sideload) IPAs and an ad-hoc Mac app on each push to `main`.

`store` mode needs a paid Apple Developer account (`DEVELOPMENT_TEAM`) and is
what enables push (through the Kłos relay), the App Group and Top Shelf data.
