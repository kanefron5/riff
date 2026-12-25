# Swipe diagnostics

Run a debug build with `RIFFVELIO_SWIPE_TRACE` set to a writable log path.

```sh
swift build
RIFFVELIO_SWIPE_TRACE=/tmp/riffvelio-swipe-trace.log .build/debug/Riffvelio
```

For an isolated library, also set `RIFFVELIO_TEST_DATA` to a separate directory.
The trace records wheel phases and deltas, table reloads, row reuse and view
attachment changes. It excludes track titles and file paths. Logging is
disabled in release builds.
