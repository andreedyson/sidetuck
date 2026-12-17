# Contributing to Sidetuck

Thanks for your interest in contributing! Sidetuck aims to stay tiny, fast, native, and dependency-free.

## Guidelines

- **Keep it native & dependency-free:** Pure SwiftUI, AppKit, Foundation, and macOS system frameworks only.
- **Keep memory & idle CPU tiny:** Avoid background timers or polling when the drawer is tucked.
- **Keep Command Line Tools compatibility:** Avoid relying on Xcode-only macro plugins (note `typealias ViewState = SwiftUI.State` in `Sources/Sidetuck/Theme.swift`).
- **Test with isolated data:** Use `SIDETUCK_DATA_DIR=/tmp/sidetuck-dev` when testing locally.

## Running Checks

```sh
swift test
scripts/build-app.sh --verify
```

If you're adding or changing behavior in `SidetuckCore`, please include unit tests in `Tests/SidetuckCoreTests/`.
