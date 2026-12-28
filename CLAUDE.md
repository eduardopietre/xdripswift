# CLAUDE.md

xDrip4iOS (`xdrip.xcodeproj` / `xdrip.xcworkspace`): iOS + watchOS CGM app in Swift. Fork of
`JohanDegraeve/xdripswift`; upstream issues are tracked there, not in this fork.

## Language and code style

- Everything written to the repository is in **English**: code, comments, tests, scripts,
  commit messages and this file (even when the conversation is in another language).
- Mimic the existing style of the surrounding code and tests:
  - New Swift files start with the standard header:
    ```swift
    //
    //  FileName.swift
    //  xdrip            (xdripTests for files in `xDrip Tests/`)
    //
    //  Created by eduardopietre on dd/mm/yy.
    //  Copyright © 2026 Johan Degraeve. All rights reserved.
    //
    ```
  - `///` doc comments on types, properties and functions, explaining *why* as well as what.
  - `// MARK: -` sections as used in the file being edited (e.g. `// MARK: - private functions`).
  - Regression tests get a type-level `///` comment describing the bug they guard against
    (see `xDrip Tests/LibreLinkUpDownloadChainTests.swift`).
- Shell scripts start with a comment block describing purpose and usage.

## Running code and tests on Linux (cloud sessions)

There is no Xcode, simulator, UIKit, CoreBluetooth, CoreData, HealthKit, etc. on Linux, so the
full `xDrip Tests` suite **cannot** run here (it needs macOS: Xcode locally or a macOS CI runner).
What **does** work: the platform-independent parts (Foundation-only logic: parsers, frame
assembly, calculations, enums/state rules), compiled and tested with the open-source Swift
toolchain. Proven on Swift 6.2.1 / Ubuntu 24.04 x86_64.

### Setup (once per container; the container is ephemeral)

```bash
linux/install-swift.sh        # official toolchain into /opt/swift (~3 GB, ~1-2 min)
```

### Commands

```bash
linux/xdrip-linux.sh list                          # available suites
linux/xdrip-linux.sh test                          # all suites, merged into one package (fastest)
linux/xdrip-linux.sh test --isolated -j 4          # each suite in its own package, 4 at a time
linux/xdrip-linux.sh test libre2-frame-assembler   # selected suites (always isolated)
SWIFT_TEST_ARGS="--filter testAnubis" linux/xdrip-linux.sh test dexcom-g6-bluetooth-slot
linux/xdrip-linux.sh coverage                      # tests plus line coverage of the app code built here
XDRIP_FUZZ_SCALE=20 linux/xdrip-linux.sh test      # fuzz tests with 20 times more inputs
linux/xdrip-linux.sh snippet linux/snippets/libre2-assembler-demo.swift libre2-frame-assembler dexcom-g6-bluetooth-slot
linux/find-type.sh SomeType OtherType              # where a type lives and what its file imports
linux/add-test-to-xcodeproj.py NewTests.swift      # register a new file of xDrip Tests in the Xcode test target
linux/check-test-registration.py                   # every test file is in the Xcode target, and on Linux or listed
linux/test_extract.py                              # tests of the tooling itself
```

The runner only works on Linux: on macOS the shim modules (`Combine`, `SwiftUI`, ...) clash with
the system frameworks of the same name and the package does not build. Use Xcode there.

**New test files must be registered in `xdrip.xcodeproj`** or they never run on macOS: there is no
Xcode on Linux, so run `linux/add-test-to-xcodeproj.py <FileName.swift>` (or
`Subfolder/FileName.swift`) after creating one. A file that cannot run on Linux must also be listed
with its reason in `linux/macos-only.txt`. `linux/check-test-registration.py` fails otherwise.

`snippet` runs any Swift script against the real app sources (use `@testable import xdrip`),
handy to probe behaviour or reproduce an issue quickly. The given suites (default: all) are merged
into one package, so any combination works.

CI: `.github/workflows/tests_linux.yml` runs the registration check, the tooling tests and all
suites on every push and pull request, and weekly other time zones, deep fuzzing and isolated
suites. `tests_macos.yml` runs the whole `xdripTests` target on pull requests and on demand.

### How it works

`linux/xdrip-linux.sh` calls `linux/generate.py`, which writes throwaway SwiftPM packages in
`$XDRIP_LINUX_BUILD` (default `/tmp/xdrip-linux`) with a library module named **`xdrip`**, so the
original test files with `@testable import xdrip` compile unchanged. Real files are **copied**,
never edited; the Xcode project is untouched. Every copy goes through `linux/extract.py`, a
tokenizer-based extractor that also drops `@objc` and `dynamic` (no Objective-C runtime) and imports
`FoundationNetworking` (URLRequest on Linux).

- By default all suites are merged into one package (`_all`): requests of several suites for the
  same file or type are combined, so nothing is declared twice.
- Only files whose content changed are rewritten, so repeated runs build incrementally.
- The exit code is non-zero when a suite fails, and also when XCTest executes a different number
  of tests than the package declares, so a test cannot silently stop running.

Each `linux/suites/<name>.txt` lists what goes in (`#` comments allowed, paths relative to the
repo root, spaces in paths are fine). Files named `_<name>.txt` are shared fragments, never run alone:

```
src     <path> [| without a, b]          # source file into module xdrip, optionally minus members
test    <path> [| without a, b]          # XCTest file, optionally minus test methods / classes
decl    <path> | TypeA, TypeB            # only these top-level declarations (and their extensions)
members <path> | Type | a, b, cases      # Type with only these members; `cases` = all enum cases.
                                         #   Requests for the same type are merged across fragments.
extract <path> | <start-regex> | <end-regex>  # raw line range (end line excluded)
testdecl <path> | TestClassA             # only these test classes
include <fragment>                       # another suite file; each fragment is added once
module  <Name>                           # shim module from linux/shim-modules/<Name>
```

Pick the narrowest directive that compiles: `src` for Foundation-only files, `decl`/`members`
for big files that mix pure logic with UIKit/CoreData (e.g. `UserDefaults.swift`, `Texts_*`,
`ConstantsHomeView.swift`), `without` for the few members or tests that cannot work on Linux.
Always write *why* something is left out in a `#` comment next to it.

### Shim modules (`linux/shim-modules/`)

Minimal stand-ins so app files keep their original `import` lines. They contain only what ported
code needs; extend them deliberately and keep them honest (no fake behaviour that could make a
test pass for the wrong reason).

| Module | Provides |
|---|---|
| `OSLog` | `OSLog`, `OSLogType` and `os_log`; nothing is logged |
| `CommonCrypto` | `CCCrypt` AES-ECB encryption (FIPS-197), validated by the Libre 3 AES-CCM test vectors |
| `SwiftUI` | `Color` (components or asset name), `Font.Weight`, `Animation`, `withAnimation`; re-exports UIKit and Combine |
| `UIKit` | `UIColor` with system colours |
| `Combine` | `ObservableObject`, `@Published` as plain storage (nothing is published) |
| `ActivityKit` | `ActivityAttributes` protocol |
| `WidgetKit` | empty |

A module's `DEPENDENCIES` file lists the shim modules it imports.

### Adding a suite

1. Pick a test file; note which test methods need CoreData, UIKit views, KVO, notifications etc.
2. Start the suite with `test <path> | without <those methods>` and iterate: build, then run
   `linux/find-type.sh` on the missing names, and add the narrowest directive for each.
   Reuse fragments (`_foundation-extensions`, `_texts-home-view`, `_app-colors`,
   `_sensor-noise-calculator`, `_sensor-health-models`, `_widget-payload`) before adding lines.
3. Never change app code just to make it build on Linux unless asked.
4. Sanity-check by temporarily breaking the logic under test and seeing it fail, then
   `git checkout --` the file.
5. When a test fails, find out whether it fails on iOS too before blaming Linux (see below).

### Current suites (41 suites, 809 tests)

| Suite | Test file (tests run on Linux) | Left out |
|---|---|---|
| `libre2-frame-assembler` | Libre2FrameAssemblerTests (3) | |
| `dexcom-g6-bluetooth-slot` | DexcomG6BluetoothSlotTests (8) | |
| `libre3-protocol` | Libre3 AESCCM, BleFraming, DataPlane, NFCActivationCommand, ReceiverID, RealtimeGlucoseReading, DataPlaneState, NFCActivationModels, PairingMessages, ClinicalReadingRecord, PatchStatus, DataSlice, ProtocolFuzz (134) | Libre3IntegrationTests, Libre3Phase6ResponseTests (CryptoKit) |
| `sensor-noise` | SensorNoisePersistenceTests (9) | |
| `glucose-range-distribution` | GlucoseRangeDistributionTests (14) | |
| `bluetooth-signal-strength` | BluetoothSignalStrengthTests (17) | |
| `calibration-readiness` | CalibrationReadinessTests (4) | |
| `online-help` | OnlineHelpTests (10) | |
| `nightscout-follower-gap-fill` | NightscoutFollowerGapFillTests (16) | |
| `cgm-g5-sensor-session-detection` | CGMG5SensorSessionDetectionTests (24) | 2 (SwiftUI state, CoreData backup) |
| `root-home-interaction` | RootHomeInteractionTests (12) | 3 (UIKit orientation, RootHomeStateModel) |
| `live-activity-warmup` | LiveActivityWarmupTests (21) | 1 (UserDefaults KVO) |
| `glucose-chart-y-axis-retention` | GlucoseChartYAxisRetentionTests (10) | 2 (GlucoseChartStateManager/CoreData) |
| `bg-reading-downstream-policy` | BgReadingDownstreamPolicyTests (3) | BgReadingTrendTests (CoreData) |
| `therapy-metrics` | TherapyMetricsTests (35) | 13 (CoreData, rendering, settings view models, UserDefaults bridging) |
| `healthkit-reading-policy` | HealthKitReadingPolicyTests (3), #283 | |
| `treatment-scale` | TreatmentScaleTests (5), #781 | |
| `nightscout-credentials-check` | NightscoutCredentialsCheckTests (4), #636 | |
| `glucose-chart-plot-value` | GlucoseChartPlotValueTests (4), #560 | |
| `bg-reading-alert-body` | BgReadingAlertBodyTests (4), #337 | |
| `add-device-screen-lock` | AddDeviceScreenLockPolicyTests (4), #418 | |
| `dexcom-session-stop-detection` | DexcomSessionStopDetectionTests (4), #775 | |
| `calendar-share-event-location` | CalendarShareEventLocationTests (3), #269 | |
| `loop-share-sensor-session` | LoopShareSensorSessionTests (2), #329 | |
| `system-time-zone-change` | SystemTimeZoneChangeObserverTests (3), #405 | |
| `remote-treatment-deletion-lookup` | RemoteTreatmentDeletionLookupPolicyTests (3), #624 | |
| `high-alert-trend-policy` | HighAlertTrendPolicyTests (4), #694 | |
| `bg-smoothing` | AlgorithmCoverageSmoothingTests (29) | |
| `calibration-readiness-evaluator` | CalibrationReadinessEvaluatorTests (14) | |
| `data-extension` | DataExtensionTests (15) | |
| `dexcom-messages` | DexcomRxMessage, DexcomTxMessage, DexcomMessageFuzz, DexcomCoverageMessage (139) | |
| `follower-policies` | FollowerDataSourceType, DataFlowPolicy, NightscoutFollowType (38) | |
| `follower-service-models` | FollowerServiceModels, WatchPayload (20) | |
| `glucose-math` | DoubleGlucoseConversion, TimeIntervalExtension, DateExtension (31) | |
| `libre-parsing` | LibreFRAMCrc, LibreSensorIdentity, LibreRawMeasurement, Libre2FrameAssemblyEdgeCase, LibreByteParserFuzz (43) | |
| `libre2-decryption` | Libre2Decryption, Libre2DecryptionFuzz (16) | |
| `m5stack-packets` | M5StackPacketRoundTripTests (5) | |
| `nightscout-models` | NightscoutDeviceStatusDecoding, NightscoutDeviceStatusRegression, NightscoutProfileModels (34) | |
| `report-clinical-math` | GlucoseReportClinicalMath, RootHomeChartRange, GlucoseReportFormatting (30) | |
| `sensor-noise-classification` | SensorNoiseClassificationTests (12) | |
| `test-support` | UserDefaultsSandbox, NetworkStub (20), the test doubles themselves | |

Anything left out of one of these files is documented in a `#` comment of its suite.

`linux/macos-only.txt` lists every test file that only runs on macOS, with the reason (68 files),
for example NightscoutTreatmentEditSyncTests (#624, CoreData), SpeakReadingAudioPolicyTests (#741,
AVFoundation) and LibreLinkUpDownloadChainTests (CoreData).

### Test doubles

`UserDefaultsSandbox.swift`, `NetworkStub.swift` and `AsyncTestConditions.swift` in `xDrip Tests/`
replace the globals the app cannot inject: `isolateUserDefaults()`, `installNetworkStub()` and
`waitForCondition { }`. Prefer them over key lists, private `URLProtocol` stubs and fixed sleeps.
Usage example: `docs/test-platform-analysis.md`, "Writing tests against the app's globals".
The app does not start its services when it only hosts unit tests (`XdripApp.isHostingUnitTests`).

`ByteFuzz.swift` feeds hostile bytes to the Dexcom and Libre parsers in the `*FuzzTests.swift` files.

### Linux differences

- `UserDefaults.object(forKey:) as? Double` returns nil on Linux for a stored `Int` (no NSNumber
  bridging); one TherapyMetrics test is left out for that.
- No Objective-C runtime: `@objc`, KVO (`observe(\.key)`), `#selector` do not work.
- Foundation is swift-corelibs-foundation: `DateFormatter`/locale and `UserDefaults` edge cases
  can differ, so a Linux pass is not proof for those.
- Combine is a storage-only shim: nothing that subscribes to publishers can be tested.
- A Linux pass validates logic only; BLE, UI, CoreData, notifications and background execution
  still need a macOS run. Tests that are flaky only when run in parallel on the simulator
  are mostly CoreData-based and are not covered here.

## Working on upstream issues

- Issues live in `JohanDegraeve/xdripswift`. Its REST endpoints are blocked in cloud sessions;
  read issues with the search API instead, e.g.
  `gh api -X GET search/issues -f q='repo:JohanDegraeve/xdripswift is:issue 624 in:number'`
  (gives title, body and comment count, not the comments). Upstream PR heads can be fetched with
  `git fetch https://github.com/JohanDegraeve/xdripswift refs/pull/<n>/head:refs/remotes/upstream-pr/<n>`.
- Public projects the app talks to (Nightscout, iAPS, Trio) can be cloned into the scratchpad to
  check their real behaviour before deciding a fix.
- Per issue: one commit with a regression test (if the code needs a seam to be testable, add it in
  that commit without changing behaviour, so the test compiles and fails), then one commit with
  the fix and `#<issue>` in the message. Add a Linux suite for the test when possible and show it
  failing before and passing after.

### Upstream issue status

Fixed with a regression test commit followed by a fix commit: #283, #329 (fields shared; iAPS
and Trio must adopt them), #337, #405, #418, #560, #624, #636, #694 (opt-in, high alerts only),
#741 (opt-in), #775, #781, #269. #795 has only a fix commit (layout-only, no unit test possible).

Recorded without commits, by decision:
- #762: solved by the open upstream PR #763 (by the reporter, with tests); skipped until it is merged.
- #540: already done, contact images use the app's semantic colours since 8e13e50.
- #111: already done, Speak Glucose can say only the value since 9ef9b98.
- #246 / #190: the delta is per 5 minutes by definition; "use five minute readings" exists.
- #708, #628: not reproducible in the current code (reported before the v7 rewrites), no sample data.
- #621: asks for a UX design, no defined behaviour to implement.
- #695: a new alarm type (carbs required), a large feature left for a product decision.
- #509: a question about logs, answered by the v7 Troubleshooting Log.
- #493: adopting a third-party build script that cannot be tested without macOS.

## Further reading

- `linux/REPORT.md`: the first version of the Linux tooling and the work on upstream issues.
- `linux/COVERAGE.md`: coverage results and the bugs found while writing the tests.
- `docs/test-platform-analysis.md`: speed and robustness of the test platform, and what is still open.

## Git

`linux_testing` combines the former branches `linux_experiments` (LibreLinkUp timer fix, first Linux
tooling, upstream issue fixes) and `test-platform-analysis-linux` (large test set, current Linux
runner, CI, test doubles, fuzzing, parser fixes, translations) with a merge commit, so the history
of both is kept.
