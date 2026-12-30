# Spatial Globe

A native Apple Vision Pro globe for environmental observations, custom spatial layers and portable recordings. SwiftUI provides the controls and RealityKit renders a placeable Earth. An optional local server accepts observations from agents.

## Build

Install Xcode with the visionOS SDK and XcodeGen. From the repository root, test the portable Swift package.

```sh
swift test --package-path Packages/GlobeCore
```

Generate and build the app.

```sh
cd apps/visionOS
xcodegen generate
xcodebuild -project SpatialGlobe.xcodeproj -scheme SpatialGlobe -destination 'generic/platform=visionOS' CODE_SIGNING_ALLOWED=NO build
```

Open the generated project in Xcode and select your signing team and a paired headset or simulator. The unsigned build verifies compilation. Installation and physical interaction require signing and hardware verification.

## Architecture

| Directory | Responsibility |
|---|---|
| Packages/GlobeCore | Validated events, world-state reducer, geodesy and recordings |
| apps/visionOS | Native controls, RealityKit globe and USGS observations |
| server | Optional authenticated ingestion service |
| spec | Event format documentation and schema |
| examples | Agent integration |
| docs | Product design and roadmap |

Inputs and replay use the same event model. The renderer consumes validated state. The initial implementation uses original code. God's Eye View supplies the behavioral and provider reference. Omniscient supplies architectural inspiration.

## Scope

This early build exercises the globe, USGS data, agent ingestion and local recording/replay. Cloud storage destinations, ArgoSpeech, a direct headset HTTPS listener, advanced terrain and remaining provider integrations are future milestones. See [the design](docs/design.md) for the complete plan. Device comfort and physical operation require headset acceptance.

## Data and development

Keep tokens in environment variables or the platform secret store. Never commit credentials, private recordings or signed URLs. Each provider has independent display, cache and export terms. Preserve attribution and observation timestamps.

Run core and server tests before opening a pull request. Keep schemas, examples and implementations consistent. Include regression fixtures for decoding, revisions and replay. Changes reach main through reviewed diffs and passing checks.

## Try agent ingestion and replay

The optional relay currently uses Python 3.11+ and SQLite. Follow [server setup](server/README.md) to generate a token, start it, submit examples/rain-event.json and export rain.ndjson. Import that file on the headset to replay the observations. The server is optional for local USGS fetches and recordings.

```sh
python3 -m unittest discover -s server -v
```

In the app, fetch earthquakes, press Record, fetch another update, then Stop. Use Share to export the NDJSON session. Import it and move the event-position slider, then Return to Live. The globe uses bundled NASA imagery. Replay is event-position based. Recordings use plain NDJSON. Segmented archives, hashes, crash recovery, textured terrain and continuous feed scheduling remain planned.

## License

Original code is available under the MIT license. External provider data retains its own terms.

## AlphaArena and district exploration

Start with KLCC or enter a place and choose Locate. Check the returned name and coordinates. Nearest flights queries the public AlphaArena flight snapshot and displays up to 100 aircraft in cyan. The timestamp describes the snapshot. Refresh manually. Recording includes these observations and removes aircraft that leave the selection on a later snapshot. City geometry is separate from event recordings.

Load district requests nearby streets and building outlines directly from Overpass. Open globe → Locate city → Zoom to district, or select Tabletop. Use the slider to inspect the block. Enter street opens a mixed immersive RealityKit space. Tap a street to jump to its midpoint or use the panel controls. Exit street returns to the workspace. The view uses approximate walls, guessed heights where absent and flat streets without route validation. It is unsuitable for real-world navigation.

Search sends place text to Apple. The flight and district actions send the selected coordinates to their respective services. The public Overpass instance is for low-volume development. Coverage and availability vary. Map data © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright), ODbL. District exports include the location and source credit.

### Experimental Unreal project

Unreal export shares District.json. Copy it to Unreal/ArenaWalk/Content/Districts/District.json before opening ArenaWalk.uproject in a source-capable UE5 editor. Create the Districts folder if needed. The file is excluded from Git. Build ArenaWalkEditor, press Play on the Entry map and use WASD and left/right arrows. The game mode reads local version 1 strips in metres, instances street and wall cubes and attempts to spawn a walking character on a free street. Missing data leaves the character stationary. No API keys are needed.

This is a separate, uncompiled Unreal prototype. The native app does not launch Unreal. Packaging, lighting, collision, headset controls, tracking origin and performance need validation. No Cesium binary, Google imagery or Gaussian splats ship here.


## Earth and 3D cities

Open the globe and drag to turn it or pinch with both hands to resize it. Reset faces Southeast Asia. Locate city centers the selected coordinates. The unlit surface uses [NASA Earth Observatory Blue Marble, July 2004](https://science.nasa.gov/earth/earth-observatory/blue-marble-next-generation/base-map/) at 8192 × 4096. This is a fixed composite, available offline.

Choose **3D city** to open the selected location in an AlphaArena web window. The version 2 share URL requests the photoreal map stack. The site controls provider access, attribution and imagery fallback. An internet connection and working WebGL are needed. This is separate from the native tabletop and street views. Google imagery is never included in the exported district.
