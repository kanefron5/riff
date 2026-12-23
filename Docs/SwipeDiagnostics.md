# Swipe diagnostics

Run a debug build with `RIFF_SWIPE_TRACE` set to a writable log path.

```sh
swift build
RIFF_SWIPE_TRACE=/tmp/riff-swipe-trace.log .build/debug/Riff
```

For an isolated library, also set `RIFF_TEST_DATA` to a separate directory.
The trace records wheel phases and deltas, table reloads, row reuse and view
attachment changes. It excludes track titles and file paths. Logging is
disabled in release builds.
