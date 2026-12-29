# Cave iOS

Native SwiftUI iPhone and iPad client for Cave's local-first smart-home and energy contracts. The same app is intended to consume either native Rattle or Blood backend; it is not itself a home controller.

## Current status

**Research prototype.** The default branch includes a reusable Swift package, an actual Xcode fixture app, and tests. The [digital-twin/UI research PR](https://github.com/LordGnomish/cave-ios/pull/3) adds a product-style home screen, local geometry viewer, charging and HEMS fixture views, limited read-only local light admission, and an unsigned arm64 physical-device build check. These additions are in draft; the prototype is not an App Store distribution, verified live household service, or live control application. Bundled data are fictional.

## What the app shows now

It opens with a home: how many lamps are on, and a tile for each room with its light and its air. A tap on a tile opens the room with its lamps, on an iPhone as a page of its own, and on a wide iPad beside the tiles. What is old or not known has a dashed frame and no light. The app speaks English and Turkish, follows day and night, and works with every size of letters. **This home is invented, and the app says so on top.** It cannot ask a real home yet, nobody can sign in, and it switches nothing. Started with the word `-fixtures`, it shows the older page with seven examples. The workflow looks at every page on an iPhone and on an iPad, and keeps the pictures for 14 days.

## Run the demo

Use macOS with Xcode and an installed iOS simulator. The reusable Swift package declares Swift tools 6.0, iOS 17 and macOS 14 minimum platforms; the Xcode app and simulator must use compatible SDKs. Hosted verification uses macos-26.

```sh
open Cave.xcodeproj
````

Select scheme **Cave**, choose an iPhone simulator, then Product > Run. No real device credentials are required. To run on a physical iPhone, the owner must configure Apple signing and a trusted paired device; do not distribute unsigned CI builds as installable apps.

## Build and test

```sh
python3 contracts/reference.py
swift test
xcodebuild -project Cave.xcodeproj -scheme Cave -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/cave-demo CODE_SIGNING_ALLOWED=NO build
````

The [actual CI workflow](.github/workflows/research-ios.yml) also installs and launches the built app in a simulator, then runs the UI fixture acceptance tests. The draft PR additionally regenerates pinned native Blood fixture bytes on x86-64 Linux, compares them with the client bundle, and builds an unsigned arm64 iOS candidate. CI success is not a signed deployment or live-control proof.

## Architecture

- `Sources/CaveUI/` contains the Swift package for shared contract admission, presentation and views; `Sources/CaveApp/` contains the app entry; `Tests/` and `CaveUITests/` contain package and UI tests.
- Default per-room controls/presentation and a whole-home mode share backend-neutral contracts with [Cave Portal](https://github.com/LordGnomish/cave-portal).
- Unknown, stale and rejected measurements remain absent rather than being fabricated. Synthetic projections never authorize a device command. Geometry and device mappings remain private, and admission rejects malformed or unsafe local data.
- Live connectivity is a separate, explicit opt-in research gate. Do not copy backend service credentials into public fixtures or bundle real home data in the app.

## Contribution and release criteria

Open focused PRs with a synthetic fixture, positive and negative tests, a reproducible build command, and an update to the affected contract and README. State which evidence is source review, native build, synthetic end-to-end, or real-device verification. Record the exact reviewed commit and CI run in the PR; do not treat green fixture tests as release or deployment evidence. Never commit household floorplans, identifying device metadata, credentials, private URLs, logs or operational configuration. Public CI uses only fictional data and no household access. Keep the existing controller authoritative until an independently verified, owner-approved migration.

## Related public projects

- [Cave Smart Home (Rattle)](https://github.com/LordGnomish/cave-smart-home) and [Cave Smart Home (Blood)](https://github.com/LordGnomish/cave-smart-home-blood): alternative native backend research.
- [Energy (Rattle)](https://github.com/LordGnomish/evcc-rattle) and [Energy (Blood)](https://github.com/LordGnomish/evcc-blood): EV and HEMS research.
- [Homelab MCP (Rattle)](https://github.com/LordGnomish/homelab-mcp-rattle) and [Homelab MCP (Blood)](https://github.com/LordGnomish/homelab-mcp-blood): native MCP admission research, not a production replacement.
