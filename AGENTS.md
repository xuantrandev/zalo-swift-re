# Repository guidance

Olaz is a SwiftPM macOS app. The Monterey port targets the mid-2015 Intel MacBook Pro running macOS 12.7.6. Read [plan.md](plan.md) for the agreed scope and [current-state.md](current-state.md) for verified progress and blockers.

## Build and verify

- Use Xcode 14.2 and Swift 5.7 for Monterey work. Check the selected developer directory, SDK version, and SwiftPM version before diagnosing compiler errors.
- Run `swift build`, `swift test`, and `./scripts/make-app.sh debug` from the repository root as the port reaches each check. The app bundle is written to `build/Olaz.app`.
- Verify renderer behavior on the target Mac with the existing `--engine-probe` harness after the pinned Zalo runtime is installed. Use the app on that Mac for the live acceptance checks in the plan.
- Update [current-state.md](current-state.md) after each verified milestone. Record the command or scenario, result, and remaining blockers. Keep live checks marked pending until they have run.
