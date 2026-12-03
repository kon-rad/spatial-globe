# Spatial Globe for Apple Vision Pro

**Created:** 2026-12-04  
**Purpose:** Implementation contract for a native spatial globe, an optional self-hosted feed service, and a portable recording format. Spatial Globe is a working title.  
**Status:** Product design and phased roadmap. See the repository README for implemented capabilities and verification.

## Key point

Build the first vertical slice around one earthquake. Show it on a tabletop globe, accept a second observation from an agent, record both, close the app, disconnect the network and replay the same two observations from a file. This exercise tests the most expensive architectural decision early: every input must produce the same versioned event before a renderer, server or recorder sees it. Once that works, expand the feed catalogue and storage destinations independently.

## Repository decision

| Reviewed baseline | Evidence and decision |
|---|---|
| [God’s Eye View at 2ddd9e3](https://github.com/bilawalsidhu/gods-eye-view/tree/2ddd9e37834b055800b69511066e85bf2fe1bb13) | Use its provider inventory, runtime behavior and tests as the parity reference. Its web stack includes Vue, CesiumJS and a server. The MIT license makes selective reuse of clearly covered adapter logic possible with the original notice. Before copying any module, inspect its dependencies, third-party notices, fixtures and asset provenance. A browser route that requires a JavaScript SDK needs its own native integration decision. Use an original name, art and app identifier. |
| [Omniscient at 3f840fe](https://github.com/SeamusWaldron/omniscient/tree/3f840fe7cdca4453bb4197a9bd55e8eb07fa7820) | Its SwiftPM manifest separates geodesy, feeds, simulation and rendering, and targets visionOS 26. The repository reports a native Cesium link and explicitly lists feeds, tile renderer and UI as unfinished. Linking a library does not demonstrate streaming tiles on the headset. Its root listing has no LICENSE and its README says the code *will* be MIT. Use the architectural observations only unless a license covering the exact revision is obtained. Build our own shell, signing, assets and fixtures. |
| ArgoSpeech | Resolve the public product described in [Journal PR 47](https://github.com/kon-rad/luminalog-oss/pull/47), pin a revision and compile a clean external consumer in CI. Verify offline transcription for each offered language and device combination. |

## User journey and app boundaries

First launch opens a placeable RealityKit volume with a bundled original globe and a clearly marked sample session. A SwiftUI window holds Sources, Inspector, Connections and Recordings. Rotate and resize with direct gestures or accessible buttons. Selecting a feature shows source, observation time, freshness, units, quality and attribution. Keep the globe stationary by default. Provide reset, reduced motion, large controls, VoiceOver summaries and an equivalent searchable list. Offer gradual detail as the user zooms. An immersive scene and high-resolution terrain are later milestones.

In Sources, enable a feed, enter a required key in a secure field, test access, and see last successful update or the reason it stopped. Record opens a preview of included layers, excluded media, destination and local space. Stop seals the local session immediately. Transfer progress is a separate state. Opening a recording gives a persistent Replay indicator, seek, speed, pause, source filters and an explicit Return to Live. Incoming live data must never change the replay scene.

## Monorepo layout and ownership

This repository contains the native app, reusable core, optional server and public format documentation.

| Future path | Responsibility |
|---|---|
| apps/visionOS/ | SwiftUI scenes, RealityView, Network.framework listener, speech, file picker, Keychain and workspace preferences |
| Packages/GlobeCore/ | Foundation-only Swift types, validation, reducer, event clock, coordinate conversion and archive reader/writer. macOS unit tests and Linux compilation for server-shared targets |
| Packages/GlobeLayers/ | Adapter registry, declarative styles, bundled base map and licensed attribution. Feed tasks submit events through the same ingestion interface as agents |
| server/ | Optional Swift service with a maintained HTTP framework, container build and disk-backed journal. Hosts provider adapters, rate limits and resumable delivery to paired clients. One owner per instance in v1 |
| spec/, fixtures/, examples/, docs/ | JSON Schema 2020-12, OpenAPI contract, format changelog, small synthetic archives, Python and Swift producers, plugin tutorial, source registry, deployment and recovery guides |
| .github/workflows/ | Test core and fixtures, build server on Linux, generate the Xcode project and build visionOS on a runner with the required SDK. Record actual runner and SDK. Keep signing out of public PR jobs |

**Data flow.** Native adapter, file importer, agent or relay → authenticate when networked → validate and enforce layer policy → append accepted event → update deterministic world state → render a bounded projection. Disk and network work run off the main actor. RealityKit updates consume immutable batches on the scene’s update path. Keep provider clients, storage adapters and RealityKit out of the reducer.

## Source coverage and adapter work

Use the [pinned DATA_SOURCES inventory](https://github.com/bilawalsidhu/gods-eye-view/blob/2ddd9e37834b055800b69511066e85bf2fe1bb13/DATA_SOURCES.md) as the enumerated backlog, including each runtime provider, Data Library item, bundled snapshot and weather product. Cross-check against the pinned runtime, configuration and attribution files. A new upstream commit requires a reviewed inventory diff. Do not use the README headline layer count as the denominator.

| Adapter family | Provider coverage and first acceptance case |
|---|---|
| Earth, place names, terrain and street imagery | Esri, OSM, OpenFreeMap, Overture, Photon, Cesium ion, Google, Mapillary, Panoramax and KartaView. Start on bundled imagery. Test missing tile fallback and visible attribution. Evaluate native coverage and terms separately for each imagery route. |
| Environmental observations and forecasts | USGS quakes, NIFC WFIGS perimeters, FIRMS hotspots, NASA GIBS/CMR imagery, OpenAQ, Open-Meteo, GFS/IFS, nowCOAST, NHC/CPHC and JTWC. Preserve observation, issue and forecast-valid times. A revised quake replaces its prior displayed state while both events survive replay. |
| Civil transport and mobility | Upstream identifies OpenSky and adsb.lol, AISStream, GTFS/GTFS-RT operators, GBFS, TomTom and OSM. Begin with bikeshare station availability and public transit. Match station and vehicle timestamps, preserve stale states and label simulations. AISStream is the reference maritime provider. |
| Space and science | CelesTrak, NASA ISS telemetry and media, Launch Library 2. Preserve orbital element epoch and propagation model version for reproducibility. Start with the ISS and validate against published reference vectors. |
| Context, places and media | iNaturalist, Acartia, radio directory and broadcasters, routing, public news services, municipal camera catalogues and historical datasets. Keep sensitive wildlife positions generalized. Link-only and metadata-only modes must survive export. |
| Additional upstream layers | Inventory military, conflict, surveillance and sensitive infrastructure overlays for parity accounting. This spec leaves operational tracking, surveillance coverage analysis and cross-layer targeting outside the implementation backlog. The civic and environmental adapters above can ship independently. |

Maintain one registry row per upstream item, including regional operators and supplementary lookups. Fields: stable ID, upstream revision/path, provider, layer, transport, credential type, supported region, freshness, attribution, evidence URL/date, display/cache/record/export rights, adapter owner, fixture, status and reason. Distinguish implemented, fixture-only, awaiting terms, unsupported native route and outside scope. No row disappears when its upstream is down. Provider sign-up and keys alone do not establish recording rights. Unverified rights default to disabled for that operation. Apply restrictions before writing any journal, checkpoint, thumbnail or relay cache. Offer live-only display through volatile memory when permitted.

## Spatial event format v1

Ship an open schema and fixtures before the first live adapter. UTF-8 JSON for one event, UTF-8 NDJSON for batches and archive segments. Each event has an immutable UUID, stable layer and entity IDs scoped to the producer, UTC RFC 3339 timestamps, a positive integer revision per entity, an operation and provenance. Full upserts replace entity state. Deletes carry the same identity and a higher revision with no geometry. Latitude/longitude follow GeoJSON order in decimal degrees. An optional third ordinate is WGS84 ellipsoid height in metres. Unknown altitude is absent. Store original measurements and datum separately when conversion is unavailable.

~~~json
{"v":1,"id":"5af75077-49df-48f5-8f94-2c6f09065cce","layer":"example.rain","entity":"gauge-17","rev":1,"op":"upsert","observedAt":"2026-12-04T03:00:00Z","geometry":{"type":"Point","coordinates":[101.69,3.14]},"properties":{"rainMm":2.4},"source":{"id":"example","quality":"synthetic"}}
~~~

Support Point, LineString and Polygon first. Add bounded multi-geometries with fixtures. Raster and gridded overlays use a footprint, valid interval, unit/legend and content-addressed attachment with MIME type, byte length and SHA-256. Only archive permitted bytes. Record an explicit unavailable marker for omitted assets. Namespaced optional extensions may be ignored and preserved. Reject an unsupported major version, invalid geometry, nonfinite numbers, malformed dates or reserved-field collisions. Provide migrations as new output files, preserving originals.

The receiver assigns a monotonic cursor per journal and an acceptedAt time. Repeated UUID with identical normalized content returns the original receipt. Reuse with changed content is a conflict. Enforce uniqueness transactionally for the journal lifetime. Higher revisions win, even after a tombstone. Equal revision with different content conflicts. Retain distinct late lower revisions as history without overwriting current state. Require one authorized writer per layer namespace. Enforce attribute, depth, coordinate and batch limits before decoding large bodies.

## Agent API and overlay plugins

Settings → Connections → Enable Local Ingest starts a foreground HTTPS listener. Advertise via Bonjour only while enabled. Show address, certificate fingerprint and connection status. Provide local network usage strings and declared service type. Pair by comparing the fingerprint displayed on the headset, then trust the certificate for this endpoint. Generate a random 256-bit personal token per producer. Show it once, store a verifier in Keychain, bind it to explicit writable layers, support expiry, rotation and immediate revocation. Send tokens only as Authorization bearer headers over authenticated TLS. Provider and storage credentials have separate Keychain entries and permissions.

| Endpoint | Contract |
|---|---|
| GET /v1/capabilities | Authenticated schema majors, batch limits, allowed layers and supported geometry |
| POST /v1/events | One event or NDJSON batch. Initial limits 256 events and 1 MiB per request. Validate then commit atomically. Return per-event UUID, cursor and accepted/duplicate status after durable commit. Agent-writable layers require recording permission and a disclosed local retention policy |
| GET /v1/health | Minimal readiness only. No layer names or secrets |
| Relay subscription | Paired headset opens an outbound authenticated connection with its last applied cursor. Relay streams bounded pages and advances acknowledgment after local commit. Return cursor-expired with a checkpoint reference when retention has elapsed |

Document 400 malformed, 401 missing/expired token, 403 wrong layer, 409 conflict, 413 too large, 422 schema violation, 429 rate limit with Retry-After and 503 temporary storage failure. Agent guide: save the example as event.json, pair, set GLOBE_URL and GLOBE_TOKEN locally, then use the command below. Retry ambiguous timeouts with the same IDs. Never disable TLS verification. The CA file is the verified certificate/trust anchor from pairing.

~~~sh
curl --cacert globe-ca.pem -H "Authorization: Bearer $GLOBE_TOKEN" -H 'Content-Type: application/json' --data-binary @event.json "$GLOBE_URL/v1/events"
~~~

A plugin is a declarative manifest naming ID, format major, allowed layer IDs, geometry types, typed property definitions with units, attribution and a built-in style (symbol, scale, color ramp and legend). Validate and preview against a sample before activation. No downloaded executable code on headset. A Python adapter on the user’s machine can transform arbitrary inputs and post standard events. Start file import with GeoJSON and mapped CSV, add documented KML/CZML subsets, JSON pointer mapping for HTTPS polling, then WebSocket and relay-side MQTT. Report unsupported constructs and bad row numbers before import. Disable external XML resources and untrusted attachment URLs. Relay fetchers use registered origins, bounded responses, redirect checks and per-provider budgets.

## Recording, replay and recovery

Record freezes layer selection and policy versions, captures an initial checkpoint of eligible visible state, and journals subsequent accepted changes, tombstones and source-health transitions. A single writer establishes the initial cursor and subscribes atomically so no change falls between snapshot and stream. Keep observedAt for inspection. Default playback clock uses acceptedAt with cursor as tie-breaker, reproducing what the viewer could have known at each instant.

Session directory: manifest.json, ordered segments/000001.ndjson.gz, checkpoints/, assets/ and a time-to-cursor index. Manifest contains format major, UUID, UTC bounds, layer definitions and attribution, sequence ranges, sizes, hashes, omissions, gaps and finalization state. Write to a local staging directory, rotate at 8 MiB uncompressed or one minute, checksum closed segments, then atomically rename completed files. Persist writer progress. On recovery truncate only an incomplete trailing record in the active staging segment. Report gaps or corruption. On low disk, seal the recoverable prefix and show why recording stopped.

Replay verifies the manifest, loads the nearest prior checkpoint, then applies events in cursor order through the same reducer. Rendering filters do not mutate the archive. Record required style definitions and the renderer/model version where derived motion matters. A failed checksum names the damaged segment. Offline replay uses bundled base imagery and archived permitted media. Compare the live reducer state and a fresh replay at selected cursors including a deletion and late arrival. Test independently authored archives against the same reader.

## User-owned storage

All four destinations accept the same finalized bytes. Keep a persistent transfer ledger keyed by session ID, destination and content hash. Upload immutable segments first, verify integrity, publish the final manifest last. Resume after app suspension or lost connectivity. Keep a local copy until remote completion can be verified. A recording is playable locally while upload is pending. Users can disconnect credentials without deleting archives.

| Destination | Write, restore and failure test |
|---|---|
| Amazon S3 | User selects bucket, region and prefix. Prefer temporary scoped credentials or relay-issued short-lived signed requests. Use multipart for large objects. Verify SHA-256 independently of multipart ETag. Interrupt, resume and restore into a clean workspace. |
| Google Cloud Storage | Use user OAuth with scoped bucket IAM or user-operated signer and resumable uploads. Protect resumable session URLs. Handle expired grants by reconnecting the account and resuming verified objects. Test a complete download after token refresh. |
| Backblaze B2 | Treat “Blaze” as Backblaze B2. Use the regional S3-compatible endpoint and bucket-restricted application key. Test against B2 itself, including multipart completion and denied prefix. Share the S3 transport only for operations validated on both services. |
| iCloud Drive | Use the app’s ubiquity container and coordinated file access. Stage locally, copy immutable files, then manifest. Distinguish local copy from iCloud transfer status. Wait for evicted files to download before verification. Restore on a second device signed into the same account. |

Show uploaded bytes, retry time, destination and actionable errors. Refuse a conflicting manifest at an existing session path. Verify archive paths and size limits during import. Keep provider keys, token material, signed URLs, voice audio and local network addresses out of archives and logs. Optional CloudKit sync later covers workspace preferences and bookmark metadata. Store credentials only in their designated secret store.

## Device rendering, voice and optional server

Compute authoritative positions in Double precision. Convert geodetic coordinates to Earth-centered Cartesian coordinates, then apply a single documented basis transform to RealityKit and scale to the globe radius. Retain Double until the final local-space Float transform. Unit-test Greenwich, the poles, both sides of the antimeridian and unknown height. Batch visible symbols by layer/style, pool labels and collision targets, and decouple feed cadence from frame cadence. Test LOD, occlusion, text contrast and pinch selection on a physical headset. Profile a 10,000-point synthetic scene for ten minutes and report p95 frame time, peak memory and thermal state against the active display refresh interval. Treat 90 Hz as a measurement target when supported. Defer Cesium Native until a spike displays a licensed tile, evicts it under a memory cap and preserves attribution on device.

Use push-to-talk with ArgoSpeech. Request microphone and speech authorization when first used. Require on-device recognition, check language support, display partial transcript, then map final text to a small local command grammar for layers, playback and recording. Ask for confirmation before starting an upload through voice. On denial, interruption or unsupported locale, stop capture and keep equivalent text/buttons available. Verify a spoken command in airplane mode on hardware, and confirm no audio or transcript appears in the exported session.

Provide a standalone mode for supported direct adapters, ingestion while active, recording and replay. A suspended headset cannot promise continuous capture. For unattended recording, explicitly select the self-hosted server as session owner. It runs the same archive writer, journals through disconnects, and exposes authenticated resume. Show distinct headset and server recording indicators. Never silently start two writers for one session. Configure server secrets at deployment, limit outbound destinations, define disk retention and document backup/restore. Ship a local container example before considering hosted operations.

## Delivery sequence and acceptance

| Order | Junior developer assignment | Evidence required to close |
|---|---|---|
| 1 | Create independent monorepo, license, toolchain pin and CI. Specify v1 schema, reducer and two producers. | Clean checkout builds. Both producers emit accepted fixtures. Duplicate, stale revision, tombstone, malformed polygon and future major tests pass. |
| 2 | Implement tabletop globe, inspector, USGS adapter and direct agent listener. | On Vision Pro another LAN device submits the sample over TLS. Marker, units and provenance appear. Revoked token fails. App relaunch and network denial produce clear states. |
| 3 | Implement local recording/replay before cloud work. | Offline round trip reproduces state at five cursor positions. Kill during capture, recover the prefix, verify explicit gap handling and corrupt-segment reporting. |
| 4 | Implement four storage destinations, one at a time. | For each, upload, interrupt, resume, sign out, reconnect and restore into an empty workspace. Compare file hashes and replay output. Keep actual account tests separate from emulator checks. |
| 5 | Add plugin manifest, importer preview, standalone Python example and agent docs. | A developer using only public docs adds a synthetic rain layer, retries a batch without duplicates, records it and opens it on a clean installation. |
| 6 | Add relay, checkpoint resume, budgets and service-owner recording. | Headset disconnects during a feed, server keeps recording, reconnect returns all accepted events exactly once in displayed state. Repeat after server restart and expired cursor. |
| 7 | Add ArgoSpeech, physical accessibility tests, batched layers and remaining provider families. | Attach device/OS/SDK, signed revision, offline voice result, profile measurements and registry counts by status. Verify each enabled provider with a rights record, fixture and opt-in live smoke check. |
| 8 | Prepare standalone distribution. | Fresh user completes first launch without a server or credentials. Publish source notices, privacy disclosures, original media, support policy and archive compatibility tests. Test distribution signing, entitlements and installation on a second headset. |

First PR should contain only the core contract, fixture, reducer and CI. Do not implement an adapter until the fixture can be consumed by both the Swift reader and an independent producer. Product decisions still open: final app name, minimum visionOS version after a device build, public code license for original work, verified provider permissions, and measured capacity for storage and rendering. These do not block the fixture.

## Primary references

- [Upstream runtime](https://github.com/bilawalsidhu/gods-eye-view/blob/2ddd9e37834b055800b69511066e85bf2fe1bb13/docs/CURRENT-STATE.md), [MIT license](https://github.com/bilawalsidhu/gods-eye-view/blob/2ddd9e37834b055800b69511066e85bf2fe1bb13/LICENSE) and [third-party notices](https://github.com/bilawalsidhu/gods-eye-view/blob/2ddd9e37834b055800b69511066e85bf2fe1bb13/THIRD_PARTY_NOTICES.md)
- [Omniscient package manifest](https://github.com/SeamusWaldron/omniscient/blob/3f840fe7cdca4453bb4197a9bd55e8eb07fa7820/Packages/GEV/Package.swift), [Apple RealityView](https://developer.apple.com/documentation/realitykit/realityview), [Network listener](https://developer.apple.com/documentation/network/nwlistener), [on-device speech requirement](https://developer.apple.com/documentation/speech/sfspeechrecognitionrequest/requiresondevicerecognition)
- [GeoJSON RFC 7946](https://www.rfc-editor.org/rfc/rfc7946), [JSON Schema](https://json-schema.org/draft/2020-12), [S3 multipart uploads](https://docs.aws.amazon.com/AmazonS3/latest/userguide/mpuoverview.html), [GCS resumable uploads](https://cloud.google.com/storage/docs/resumable-uploads), [B2 S3-compatible API](https://www.backblaze.com/docs/cloud-storage-s3-compatible-api), [Apple ubiquity containers](https://developer.apple.com/documentation/foundation/filemanager/url(forubiquitycontaineridentifier:))
