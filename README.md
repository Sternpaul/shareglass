# Shareglass

An iOS app for browsing SMB shares and playing videos and images of nearly any format
(VLCKit + ImageIO). Read-only, streams directly from the share, no local library.

## How it is built

GitHub Actions builds an **unsigned IPA**, and SideStore signs it on the phone.
Each run builds the IPA once:

- **Push to `main`:** runs the unit tests, builds the IPA and publishes it as a GitHub
  Release (`v0.1.<run number>`), so SideStore offers it as an update. The 5 newest
  releases are kept.
- **`[skip release]` in the commit message:** builds and tests without publishing; the IPA is
  attached to the run as an artifact.
- **Pull requests:** build and test only (IPA as an artifact).
- **Changes to Markdown files only:** no build.

To start a new minor version, change `MARKETING_VERSION` in `project.yml` (e.g. `0.2.0`).

### SideStore source

In SideStore, go to *Sources → +* and add:

```
https://github.com/Sternpaul/shareglass/releases/latest/download/sidestore-source.json
```

Install Shareglass from that source. New releases then show up as updates.

## Repo layout

| Path | What |
|---|---|
| `project.yml` | XcodeGen spec (targets, packages, Info.plist keys). Edit this, not an `.xcodeproj`. |
| `Shareglass/` | App sources |
| `ShareglassTests/` | Unit tests (run in CI) |
| `scripts/fetch-vlckit.sh` | Downloads MobileVLCKit 3.7.5 into `Vendor/` (checksum-verified) |
| `scripts/build-ipa.sh` | Builds the unsigned IPA |
| `scripts/make-source.sh` | Writes the SideStore source JSON for a release |
| `.github/workflows/build.yml` | The only workflow: test, build, release |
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
