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

In the app, fetch earthquakes, press Record, fetch another update, then Stop. Use Share to export the NDJSON session. Import it and move the event-position slider, then Return to Live. The initial globe is a plain sphere. Replay is event-position based. Recordings use plain NDJSON. Segmented archives, hashes, crash recovery, textured terrain and continuous feed scheduling remain planned.

## License

Original code is available under the MIT license. External provider data retains its own terms.
