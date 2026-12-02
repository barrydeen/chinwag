# Contributing to Chinwag

Thank you for your interest in contributing to Chinwag! This project aims to stay minimal, fast, local-first, and pleasant to read and maintain.

## Development Setup

1. Install [Flutter](https://docs.flutter.dev/get-started/install) (`>=3.44.0`, Dart `^3.12.0`).
2. Install JDK 17+ and the Android SDK if you plan to build or run the Android app.
3. On Linux, ensure SQLite development headers are installed so `sqflite_common_ffi` can run tests:
   ```bash
   sudo apt-get install libsqlite3-dev   # Debian / Ubuntu
   ```
4. Fork and clone the repository, then fetch dependencies:
   ```bash
   git clone https://github.com/barrydeen/chinwag.git
   cd chinwag
   flutter pub get
   ```

## Formatting, Analysis & Tests

Before opening a pull request, make sure all local checks pass cleanly:

```bash
# Format Dart code
dart format lib test

# Verify formatting matches CI
dart format --output=none --set-exit-if-changed lib test

# Run static analysis (must report 0 issues)
flutter analyze

# Run the full test suite
flutter test

# Verify the Android debug build
flutter build apk --debug
```

## Pull Request Guidelines

- **Keep changes focused:** One logical feature, bug fix, or refactor per PR.
- **Include tests:** Add or update unit, widget, or integration tests covering your change.
- **Respect the architecture:** Keep domain models and interfaces in `lib/core`, persistence in `lib/data`, and feature logic cleanly isolated under `lib/features/*`.
- **Keep the UI calm and monochrome:** Follow the Material 3 theme tokens in `lib/app/theme.dart` without introducing visual clutter.
- **Describe the why:** Explain the problem solved and how you verified it in the PR description.

## Dependency License Policy

Chinwag is licensed under the MIT License and maintains a **strict permissive dependency policy**:

- All direct and transitive packages added to `pubspec.yaml` or `android/app/build.gradle.kts` **must** use an MIT-compatible permissive open-source license (**MIT**, **BSD-2-Clause**, **BSD-3-Clause**, **ISC**, or **Apache-2.0**).
- Copyleft dependencies (GPL, LGPL, AGPL, MPL, etc.) and proprietary/closed-source SDKs are not accepted.
- Avoid adding new dependencies when the standard library or existing packages suffice.

## Code of Conduct

Participation in this project is governed by the [Code of Conduct](CODE_OF_CONDUCT.md).
