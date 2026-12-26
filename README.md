# Bitsmith

**A local workbench for understanding and editing firmware images.**

**English** · [简体中文](README.zh-CN.md)

[Source](https://github.com/turlamai-labs/bitsmith) · [Issues and feedback](https://github.com/turlamai-labs/bitsmith/issues)

> **Development preview.** The engine and the desktop workbench are implemented and covered by tests, and development-preview installers are published. Full cross-platform installation qualification is still pending. Do not use it to prepare production firmware without independent verification. No purchase, trial expiry or paid feature gate is planned during this development phase.

## What it is for

Firmware engineers handling Intel HEX, Motorola S-record (S19/SREC) and raw BIN need to edit **memory images**, not records as arbitrary ASCII text. The long-term workflow is:

1. Parse input formats into an address-to-byte model and explain individual records.
2. Inspect ranges, holes, overlaps and record checksums before editing.
3. Make semantic changes, then regenerate valid records and checksums on save.
4. Perform routine operations: fill, offset, crop, merge, convert and CRC.

**Status:** the four workbench views (records, image, operations, learn) run against the Racket engine through the typed bridge — parsing, live checksum verification, semantic operations, format conversion, CRC presets and file open/save are implemented; packages are published for five platform/architecture combinations; installation qualification is incomplete.

## Platforms and getting started

Designed for macOS, Windows and Linux, using a Racket domain engine and a system-WebView UI via [Glaze](https://github.com/turlamai-labs/glaze).

### Install from a release

Release assets (deb/rpm/AppImage/Flatpak/tar.gz, DMG/zip, MSI/zip) ship with each [tagged release](https://github.com/turlamai-labs/bitsmith/releases); the [product page](https://bitsmith.jrtx.site/) serves them through `dl.jrtx.site`. Verify the download before running it:

```bash
gh release download v<version> --repo turlamai-labs/bitsmith --pattern 'bitsmith-<version>-macos-arm64.dmg'
gh release download v<version> --repo turlamai-labs/bitsmith --pattern SHA256SUMS
shasum -a 256 -c SHA256SUMS --ignore-missing
```

The built-in **Check for updates** (records view, sidebar foot) only *notifies*: it verifies an Ed25519-signed update manifest and opens nothing by itself; the download and install stay in your hands.

The [v0.1.0 release](https://github.com/turlamai-labs/bitsmith/releases/tag/v0.1.0) reports five successful build legs, signed update-manifest verification and a macOS arm64 DMG launch smoke. Its macOS packages are ad-hoc signed, not Developer ID signed or notarized; Linux and Windows real-machine installation smoke is still outstanding. Consult each release's verification status and treat unqualified packages as development builds.

## Command line for agents

Every core use case is also a typed operation that an AI agent or script can call; `racket cli.rkt --help` lists the operation table. Results are JSON, the exit code is 0 on success, 1 for an operation error and 2 for a usage error.

```bash
racket cli.rkt inspect path=fw.hex
racket cli.rkt crc path=fw.hex preset=CRC-32/MPEG-2 start=0x08008000 end=0x0800FFFF
racket cli.rkt crc path=fw.bin preset=sum8 start=0x08000000 end=0x0800000F value=reject
```

`inspect` detects the format, verifies every record checksum and reports segments, gaps and the records that failed verification. `crc` computes a CRC or checksum over an address range (`CRC-32/MPEG-2`, `CRC-32/BZIP2`, `CRC-32/ISO-HDLC`, `CRC-16/XMODEM`, `sum8`); unmapped bytes inside the range are filled with `0xFF` or `0x00`, or `reject` fails instead. Editing and conversion are GUI-only for now (#28).

## Data and privacy

The intended workflow is fully local. Firmware contents must not be sent to online converters or a cloud service; no account is part of the core design. Treat every edited image as untrusted until independent format, checksum and target-memory-map validation succeeds. Keep the original input and a backup.

## Related tools

[Crucible](https://github.com/turlamai-labs/crucible) consumes firmware images during a declared ECU flashing workflow. Bitsmith prepares or inspects an image; Crucible owns communication with the ECU.

### Building from source

Requires [Racket](https://racket-lang.org/) 9.0+ with the `glaze` package installed (`raco pkg install --auto glaze`), `keel` for the command line (`raco pkg install --auto git+https://github.com/turlamai-labs/keel.git`) and `crypto` (`raco pkg install --auto crypto`, needed by the update check).

```bash
raco test shared/engine/   # engine unit tests + agent operation table (round-trip verified samples)
raco glaze schema check    # API contract against the reviewed baseline
raco glaze verify          # native-window acceptance: loads, asserts, screenshots
racket cli.rkt --help      # agent entry: the operation table as a command line
racket main.rkt            # run the desktop workbench
```

## Development and feedback

Review current work in [Issues](https://github.com/turlamai-labs/bitsmith/issues). Please report a minimal **synthetic** sample image, expected and actual addresses/checksums, and platform information; never upload confidential production firmware. Contribution rules and the checks to run before pushing are in [CONTRIBUTING.md](CONTRIBUTING.md).

## License

AGPL-3.0; see [LICENSE](LICENSE). Third-party components shipped in the packages are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). The current family decision is [delivery before monetization](https://github.com/turlamai-labs/turlamai.github.io/blob/master/PORTFOLIO.md); it does not alter the source license.
