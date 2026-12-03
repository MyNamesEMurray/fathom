# Fathom

3D scanner for iPhone (LiDAR, ARKit, Object Capture). SwiftUI, Swift 6, iOS 27.

There is no Mac in the loop. GitHub Actions builds, tests and uploads everything.

## Project

- `project.yml` is the source of the Xcode project (XcodeGen). `Fathom.xcodeproj` and `Config/Info.plist` are generated and not committed.
- `Sources/` app code, `Tests/` unit tests (Swift Testing). Only pure logic is tested: LiDAR, camera and ARKit do not run in the simulator.
- Bundle ID: `com.exaltedpixels.Fathom`.

## How the app works

| Folder | What |
|---|---|
| `Sources/Capture` | Pure logic: keyframe selection (tracking, speed, novelty, blur, coverage gain), motion meter, sharpness, coverage grid, mesh file format, scan manifest |
| `Sources/Scan` | ARKit session (`ScanEngine`): LiDAR mesh with classification, scene depth, high resolution keyframes, focus and exposure lock, coverage overlay, warnings, haptics |
| `Sources/Processing` | Mesh cleanup, Object Capture (`PhotogrammetrySession`, `.reduced` detail, the only level iOS offers), fallback: photos projected onto the LiDAR mesh, OBJ and PLY writers |
| `Sources/Library` | Scan list, 3D preview with orbit and two-tap measuring, export through the share sheet |

Object mode with 10 or more keyframes tries Object Capture first. Room mode, or a failed, cancelled, memory-starved or overheated Object Capture, uses the LiDAR mesh with projected photos. RoomPlan is not used: it outputs walls and boxes, not a textured mesh.

Each scan is a folder in the app's Documents (visible in Files, On My iPhone, Fathom):

| File | Content |
|---|---|
| `scan.json` | Mode, keyframes with camera pose and intrinsics (ARKit conventions, metres) |
| `frame-N.heic` | Keyframe photo, sensor orientation (landscape) |
| `depth-N.f32`, `confidence-N.u8` | LiDAR depth (Float32, metres) and confidence, row by row, with their own camera in `scan.json` |
| `mesh.bin`, `mesh-clean.bin` | Raw and cleaned LiDAR mesh (`MeshData` format) |
| `result.json`, `model.usdz` or `textured/` | Processing result |

### Needs testing on a device

The simulator has no LiDAR, so none of this runs in CI:

- Coverage colours, warnings and haptics while scanning.
- Focus, exposure and white balance staying locked (ARKit may override them).
- Object Capture: whether it accepts the samples, the gravity axes (`Gravity.inDeviceFrame`, derived, not documented by Apple), real-world scale, and run time.
- Fallback texture alignment, and run time on large room meshes.
- USDZ and OBJ export through SceneKit and ModelIO, and measuring on the photo model.
- Processing stops if the app stays in the background for more than about 30 seconds.

## CI (`.github/workflows/ios.yml`)

Runner: `xcode-27`, GitHub's hosted Xcode 27 image (the same label TubeRemote, LensLink and Buzzwire-Godot use). Free for this public repo.

| Trigger | What runs |
|---|---|
| Push to any branch | Unit tests on a simulator, unsigned device build, `Fathom-unsigned-<run>` IPA artifact |
| Pull request from a fork | Same as a push. Same-repo PRs are already covered by the branch push. No secrets. |
| Manual run, `upload_to_testflight` off | Same as a push |
| Manual run, `upload_to_testflight` on | Build, then sign, upload `Fathom-signed-<run>` IPA artifact, upload to TestFlight |
| Tag `v*` (for example `v0.2`) | Build, then sign and upload with the app version taken from the tag (`0.2`) |

The build number is `github.run_number` of this workflow, so it always rises. Renaming or recreating `ios.yml` resets that counter: then push the next build past the last one in App Store Connect.

Docs-only changes (`*.md`, `docs/`) do not start a build.

The unsigned IPA cannot be installed as is. Sideload it with a tool that re-signs it with your Apple ID (Sideloadly, AltStore), or use TestFlight.

### Upload to TestFlight

1. GitHub, Fathom repo, **Actions** tab.
2. Select **iOS** in the left list.
3. Click **Run workflow**, pick the branch (normally `main`).
4. Tick **upload_to_testflight**.
5. Click **Run workflow**.

The `testflight` job runs after the build job passes. The build shows up in App Store Connect, TestFlight tab, after Apple finishes processing (5 to 30 minutes).

Or push a tag: `git tag v0.2 && git push origin v0.2`.

## One-time setup

### Repository secrets

Settings, Secrets and variables, Actions, New repository secret. Same names and values as in TubeRemote and Buzzwire-Godot.

| Secret | Value |
|---|---|
| `ASC_KEY_ID` | App Store Connect API key ID (10 characters) |
| `ASC_ISSUER_ID` | Issuer ID (UUID shown above the key list) |
| `ASC_KEY_P8` | The whole `.p8` file, including the `BEGIN`/`END PRIVATE KEY` lines |
| `APPLE_TEAM_ID` | Developer Team ID (10 characters, Membership details) |
| `APPLE_DISTRIBUTION_CERT_P12` | Optional, recommended. Base64 of the team's Apple Distribution `.p12` (the one made for Buildplate works) |
| `APPLE_DISTRIBUTION_CERT_PASSWORD` | Its export password. Required if the `.p12` is set |

The API key needs the **App Manager** (or Admin) role so it can create the App Store provisioning profile.

Without the `.p12`, the export asks Apple for signing assets and may create a new distribution certificate per run until the account hits its cap.

### Apple Developer portal

1. Certificates, Identifiers & Profiles, Identifiers, **+**, App IDs, App.
2. Bundle ID: Explicit, `com.exaltedpixels.Fathom`. Description: Fathom.
3. No capabilities are needed yet.

Profiles are created by the workflow (`-allowProvisioningUpdates`).

### App Store Connect

1. Apps, **+**, New App. Platform iOS, name Fathom (or any free name), language English, bundle ID `com.exaltedpixels.Fathom`, SKU `fathom`.
2. The first upload needs this record to exist.

### Repository settings

- Settings, Actions, General, **Fork pull request workflows from outside collaborators**: choose **Require approval for all outside collaborators**.
- Never commit certificates, `.p12`, `.p8`, provisioning profiles or keys. `.gitignore` blocks those file types.
