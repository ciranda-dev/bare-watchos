# Bare on watchOS

A peer-to-peer **shared switch** for watchOS - the watch shell over [bare-switch-core](https://github.com/holepunchto/bare-switch-core), the same core behind [bare-ios](https://github.com/holepunchto/bare-ios) and [bare-macos](https://github.com/holepunchto/bare-macos). Flip the switch on the watch and it flips on every other copy, and back. A worklet runs the switch on a thread of its own through [bare-kit-swift](https://github.com/holepunchto/bare-kit-swift), on QuickJS-NG ([libqjsng](https://github.com/holepunchto/libqjsng)), as V8 doesn't run on watchOS.

A watch gives an app no sockets, only `URLSession`, so the worklet reaches the DHT through a relay over plain HTTP: [`@ciranda/dht-relay`](https://github.com/ciranda-dev/hyperswarm-dht-relay) over [`@ciranda/dht-relay-http`](https://github.com/ciranda-dev/dht-relay-http), with `URLSession` from [bare-foundation](https://github.com/holepunchto/bare-foundation). The relay never holds a key (`custodial: false`): Noise runs end to end between the watch and its peers, and the relay forwards ciphertext. A relayed node can connect to peers but not accept them, so the watch joins the topic as a client and finds the peers that announce it, such as bare-ios, bare-macos or `peer.js`. When the relay goes away, the watch joins again through it every 5 seconds.

> [!NOTE]
> Holepunch archived `@hyperswarm/dht-relay` on 2026-10-15, marked experimental. This builds on `@ciranda/dht-relay`, Ciranda's maintained fork of it, which speaks the same protocol and adds five fixes a relayed client needs: it drops the keep-alives of its peers when it holds no custody, leaves no unhandled rejection when its stream fails to open, gives its streams a round trip time, reads as destroyed only once it is, and ignores a Noise reply that comes after its handshake completed.

## Building

Needs macOS with Xcode (the watchOS and watchOS Simulator SDKs), git, Node with npm, and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
./build.sh
```

It fetches the repositories the app builds from into `vendor/`, each at the commit it pins, applies [`patches/`](patches), builds Bare Kit for watchOS from them with QuickJS-NG, installs the npm dependencies with the patched packages over them, adds watchOS prebuilds to the addons the worklet loads, and builds the app for the watchOS simulator and, unsigned, for watchOS devices.

Then build again or open it in Xcode, launched from a shell with `BARE_KIT_LOCAL=1` set, which makes bare-kit-swift use the `BareKit.xcframework` that `./build.sh` puts in `vendor/bare-kit-swift`:

```sh
BARE_KIT_LOCAL=1 xcodebuild -scheme App -destination 'platform=watchOS Simulator,name=Apple Watch Series 11 (46mm)' build
```

The scheme's pre-actions link the native addons (`bare-link`) and pack the worklet (`app/app.js` -> `app.bundle`). The project embeds the addon frameworks that `app/addons/addons.yml` lists, which `./build.sh app` writes after linking them, so run it again when npm resolves a new version of an addon.

`SIMULATOR` names the simulator `./build.sh app` and `./build.sh run` use, `Apple Watch Series 11 (46mm)` by default.

The `RELAY_URL` build setting names the relay, `http://localhost:49443` by default. The app allows plain HTTP only to this computer (`NSAllowsLocalNetworking`), so a watch needs the relay over HTTPS:

```sh
BARE_KIT_LOCAL=1 xcodebuild -scheme App -destination 'generic/platform=watchOS' RELAY_URL=https://relay.example.com build
```

## Running

Start the relay, the CLI of [`@ciranda/dht-relay-http`](https://github.com/ciranda-dev/dht-relay-http), and a peer on the computer, then the app in the simulator:

```sh
npx dht-relay-http --host 127.0.0.1
node peer.js
```

Press enter in `peer.js` and the switch flips on the watch, flip it on the watch and it flips in `peer.js`. The watch looks the topic up when it joins and every 10 minutes after, so start the peer first.

## Patches

`build.sh` builds from Bare v1.40.2, bare-kit v3.5.2 and bare-kit-swift v2.6.1, at the commits their tags name, with QuickJS-NG 0.18.0 from libqjsng. Bare supports watchOS upstream since [v1.37.1](https://github.com/holepunchto/bare/releases/tag/v1.37.1), and so do cmake-toolchains, cmake-bare, bare-addon-resolve, bare-link and bare-pack, which come from npm as released, and bare-kit v3.5.2 builds for watchOS as it is. [`patches/`](patches) carries what upstream still lacks, each on top of the commit `build.sh` pins:

- **libuv** (v1.53.0): the `uv_spawn()` stub of tvOS and watchOS compiles again.
- **cmake-napi** (v1.5.0): `watchos` as a platform and `arm64-32` as an architecture, as in cmake-bare.
- **bare-kit-swift** (v2.6.1): watchOS in its package and its CMake build.
- **sodium-native** (v5.3.0): builds for watchOS.
- **bare-foundation** (v0.1.1): `URLSession` data tasks, cancelled when Bare exits with one in flight.
- **bare-switch-core** (v1.3.0): a session can join as a client only, and the Swift spec builds again with bare-rpc-swift 1.

## Results

[`RESULTS.md`](RESULTS.md) has a run of this build in the simulator on 2026-12-22, and the runs of November 2026, in the simulator and on a real Apple Watch, with the pins and patches of that time (Bare v1.36.2, `@hyperswarm/dht-relay`).

## License

Apache-2.0
