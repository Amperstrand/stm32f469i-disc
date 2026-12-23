# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- CI gains the embassy BSP's gates — an MSRV job, `cargo-machete`, `cargo-deny`
  (advisories reported, bans/licenses/sources blocking; `deny.toml` new) — and the
  MSRV job found the manifest's `rust-version` was not true: the graph needs 1.95
  (the fork's `stm32f4xx-hal` 0.23 requires it), where it said 1.87. It says 1.95,
  proven on 1.95.0 with every feature. `embedded-graphics-core` is in the machete
  ignore list with its reason (the `framebuffer` feature turns it on by name).

### Fixed

- CI and `make check` work on `main` again. Both built examples from a hand-kept
  list that named fifteen examples which no longer exist (`defmt_hse_test`,
  `defmt_smoke`, `display_touch`, `fmc_sdram_test`, `gpio_hal_blinky`,
  `sdio_raw_test`, `test_all`, `test_dma`, `test_gpio`, `test_lcd`, `test_led`,
  `test_sdram_full`, `test_timers`, `test_uart`, `usb_cdc_serial` — counted from
  the old files against what cargo declares). CI had been red on `main` since
  2026-08-06 and `make check` failed at its first example. Neither keeps a list
  now: `scripts/build-examples.sh` builds every example cargo declares, in a
  configuration that satisfies it (`--examples` with default features, then with
  `--all-features`).
- `run_tests.sh` reads its suites from cargo instead of a list that named suites
  which no longer exist. `all` runs every example that is not a `display_*`, not
  usb, not explicit-only (`--list` prints them: `hw_diag`, `test_sdram`,
  `test_touch`); an unknown name says what the crate declares; a run that
  executed no suite exits 2. Asked for by name, a USB example is refused with the
  command that is right for it (`make usb-test`: probe-rs breaks USB timing on
  this board) and a `display_*` example prints its `probe-rs` command with the
  features cargo says it needs. `test_soak` runs with no time limit, where
  before every path killed it at 120 s. And the ELF's path is read from cargo's
  own message: the runner guessed `./target/…`, and a `target-dir` in any
  config — `~/.cargo/config.toml` on the bench host sets one — made it report a
  good build as "ELF not found". **Checked by parse, `shellcheck`, `--list`,
  `--help`, the refusals and a build only — not on a board.**
- The command the runner prints for a `display_*` example runs. It was
  `probe-rs run --chip … --target … --example … --features …`, the syntax of
  cargo-probe-rs without its `cargo`: plain `probe-rs run` refuses `--target`
  (0.31, on the bench host), so the one command the runner printed for a
  display example could not run — copied into a loop on 2026-12-21, it
  flashed nothing, five times, and a dark panel was nearly read as the
  code's. It now builds the example as it builds a suite (release, with the
  features cargo declares for it) and prints the `probe-rs run` line it uses
  for a suite: the probe from the list, the chip, the protocol, and the file
  cargo built. **Checked on the board (2026-12-21): the printed line, copied
  as printed, flashed `display_hello_eg` and the panel drew it.**

- The runner names its probe. With more than one debug probe on the host and
  no `PROBE_SERIAL`, it refuses — printing `probe-rs list` — instead of
  guessing which board to flash (the bench host has the F469's ST-Link and
  an ESP JTAG on it). A named serial is looked up in the list — the list is
  where its VID:PID comes from — and `probe-rs` gets the selector it
  documents, `VID:PID:Serial`, as `--probe` and as `PROBE_RS_PROBE`; a
  serial that matches no probe refuses.
- A single-suite run no longer ends silently when the suite has already
  finished by itself: the `kill` that reaps `probe-rs` failed under
  `set -e`, and the run exited 1 with no result and no report. (`all` was
  not affected: its calls are guarded.)
- A suite passes only if it ran, and only if it finished. No test line and
  no `SUMMARY` — a target that could not be connected, a probe that could
  not open, a run that said nothing — is `NO RESULT`; a run that stopped
  before its summary, after some passes (the probe lost on the way), is
  `INCOMPLETE`. Both are failures, whatever a count of zero failed tests
  says. Every suite ends with its `SUMMARY`; the soak, which never
  summarises, therefore reads as unfinished however it ends other than by
  a stop by hand — as it should.
- A single-suite run exits 1 when its suite failed; it exited 0 whatever
  the result.
  All found with a fake `probe-rs` first on `PATH`, which shows the
  refusal, the selector, and the single-suite paths end to end: a real
  result passes, a probe that fails before any test fails with its exit
  code, a silent probe fails.

- `scripts/usb_test.sh` reads its ELF's path from cargo's own message, as the
  runner does; it guessed under `./target`, and under a target-dir set
  elsewhere (the bench host's) the USB test stopped at "No such file" after a
  good build — the third copy of the same guess in this repository.
- `test_usb_standalone` answers `PING` with `PONG`. It compared the packet
  as read against `"PING\r"`, `"PING\n"` and `"PING"` — never `"PING\r\n"`,
  which pyserial and every terminal send as one packet — so the command fell
  to the echo, and on the board 2026-12-21 `PING` got no `PONG` 10 times of
  10 (the tests that passed had passed on the echo). The line ending is
  taken off now, whichever it was; `STATS` and `BYE` the same way. And one
  line per command: `STATS` answered in two, the host reads to the first
  line ending, and the second line was taken as the next command's answer —
  the first `PING` lost its `PONG` to it and every answer after was one
  behind. The host drops what is still waiting before it asks.
- `test_touch`'s chip-ID check waits for the controller and requires an ID
  (#43). It read register `0xA8` about 120 ms after the panel's power was
  toggled and passed on any successful read; on the board it read `0x00` — the
  controller is not awake yet — and reported 5 of 5. It now polls for a
  non-zero ID for at most a second and fails if the read fails or the ID stays
  `0x00`. **Seen on the board (2026-12-21): `FT6X06 chip ID: 0x11 (first
  non-zero 400 ms after the first read)`, 5 of 5 — and, pointed at an address
  nothing answers at, `I2C error: "NoAcknowledge(Address)"`, `FAIL I2C read
  failed`, 4 of 5.** Not seen: the branch for an ID that stays `0x00`; no
  controller at hand does that.

### Changed

- `stm32f4xx-hal` is pinned at the fork's canonical line (`fc4c83e`): the
  seven DSI fixes it already had, with upstream `master` merged — a clean
  merge, and both of this fork's consumers build against it unchanged. On
  the board (2026-12-21, through this runner): `hw_diag` 24/24, `test_sdram`
  10/10, `test_touch` 5/5, and the USB test 5 of 5. `restore_pllsai_dividers`
  stays, and its comment says why on both lines: on the old one it repaired
  what `DisplayController::new()` clobbered; on this one the HAL writes only
  N and R, so it is where P and Q are set.
- `nt35510` is pinned at the tag `v0.2.1` (`49a372c`) — the one rev of that crate
  the fleet pins; the embassy BSP has it too. It was `263d8e4` (0.2.0). The two
  commits between only add power and diagnostics helpers and make `read_id`
  public.

### Added
- DisplayOrientation support with landscape LTDC timing
- TouchError enum for touch driver (replaces Result<T, ()>)
- DisplayInitError enum with try_new() fallible init
- defmt removed from default features

### Changed
- NT35510/OTM8009A init now uses orientation parameter

## [0.3.0] - 2026-04-XX
### Added
- ARGB8888 display support with FramebufferView wrapper
- display_test_rgb888 example for ARGB8888 verification
- usb_minimal example from gm65-scanner
- step logging to init_panel and init_display_full

### Changed
- Consolidated examples from 26 to 8 dual-purpose examples
- Updated nt35510 pin to v0.2.0 (ea1ac3a)
- Bumped HAL fork to 05d999d

### Fixed
- Removed defmt from default features (was leaking into consumers, breaking USB)
- Fixed hw_diag touch chip ID check: accept any non-zero ID (board returns 0x11)
- Fixed probe() call in nt35510 initialization
- Fixed unused_variables warning in lcd.rs
- Fixed build errors in display examples
- Added required-features for framebuffer-dependent display_hello_eg example

### Docs
- Added missing documentation to lcd.rs
- Added cross-references to async BSP, known-issues link
- Removed outdated Open Issues section from AGENTS.md
- Expanded CI coverage, updated evidence, added hardware checklist

### Tests
- Improved SDRAM tests: trim fast test to 10, rewrite soak with bit fade + full 16MB
- Updated AGENTS.md: hw_diag verified 24/24
