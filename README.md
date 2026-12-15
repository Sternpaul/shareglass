# Shareglass

An iOS app for browsing SMB shares and playing videos and images of nearly any format
(VLCKit + ImageIO). Read-only, streams directly from the share, no local library.

## How it is built

GitHub Actions builds an **unsigned IPA**, and SideStore signs it on the phone.

- **Every push to `main`:** generates the Xcode project, runs the unit tests in the iOS
  Simulator and builds an IPA. Download it from the run's **Artifacts** section.
- **Tag `vX.Y.Z`:** publishes a GitHub Release with `Shareglass.ipa` and a SideStore source file.

```bash
git tag v0.1.0 && git push origin v0.1.0
```

### SideStore source (automatic updates)

Add this source once in SideStore (*Sources → +*):

```
https://github.com/<owner>/<repo>/releases/latest/download/sidestore-source.json
```

New releases then appear as updates in SideStore. This only works with a **public** repo,
because SideStore can't download release files from a private one.

## Repo layout

| Path | What |
|---|---|
| `project.yml` | XcodeGen spec (targets, packages, Info.plist keys). Edit this, not an `.xcodeproj`. |
| `Shareglass/` | App sources |
| `ShareglassTests/` | Unit tests (run in CI) |
| `scripts/fetch-vlckit.sh` | Downloads MobileVLCKit 3.7.5 into `Vendor/` (checksum-verified) |
| `scripts/build-ipa.sh` | Builds the unsigned IPA |
| `scripts/make-source.sh` | Writes the SideStore source JSON for a release |
| `sidestore/` | Source template and icon |

## Building on a Mac (optional)

```bash
brew install xcodegen
scripts/fetch-vlckit.sh
xcodegen generate
open Shareglass.xcodeproj
```

## Licenses

VLCKit (LGPL 2.1) and AMSMB2/libsmb2 (LGPL 2.1) are used unmodified.
