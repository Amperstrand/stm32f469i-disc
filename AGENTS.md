# stm32f469i-disc

Board support crate for the STM32F469I-DISCOVERY kit. An async version using Embassy is available at [embassy-stm32f469i-disco](https://github.com/Amperstrand/embassy-stm32f469i-disco). Plan is to upstream fixes and improvements to stm32f4xx-hal and related crates once testing is complete.

## Status: Active

This BSP is actively developed and tested. An Embassy async version exists at `embassy-stm32f469i-disco` for async use cases. Upstream contributions to `stm32f4xx-hal` and related crates are planned once hardware testing is complete and all decisions are finalized.

## Known-Good Pins

| Commit | Notes |
|--------|-------|
| `e9b96f8` (main until 2026-04) | HAL bump 05d999d, step logging, hw_diag chip ID fix, hw_diag device verified 24/24 |
| `93bbf39` | HAL bump 05d999d, init_panel/init_display_full step logging |
| `85c50eb` | BoardHint::Auto + probe_board_revision() I2C detection |
| `d12977e` | Comprehensive audit: bugs, docs, code quality, metadata |
| `5290ae7` | USB standalone test, RNG/ADC tests, host companion |
| `da9fdb2` | LTDC init refactors, double-framebuffer merge, ForceNt35510 hint |

## Hardware Test Evidence

All testing performed on STM32F469I-Discovery board (B08 revision, NT35510 panel).

### Test Date: 2026-12-21

The repaired runner on the board, nobody at the panel. Three holds on
`f469-specter-film`, signed `stm32f469i-disc#36~…`, `#37~…`, `#38~…` via
`conwrt-bench`'s `bench_take.py` under the bench lock, each released on
exit; `PROBE_SERIAL=066FFF505567494867224125` (the bench host has a second
probe on it).

| What | HAL `0c5bc3d` | HAL `fc4c83e` (the canonical line, #38) |
|---|---|---|
| `./run_tests.sh all` — `hw_diag` | 24/24 | 24/24 |
| — `test_sdram` | 10/10 | 10/10 |
| — `test_touch` | 5/5 | 5/5 |
| `make usb-test` (`test_usb_standalone`: st-flash + the CDC cable) | 5/5 after #37 — 10/10 PINGs, the 64-byte echo, 60,258 echoes in 30 s (2008.6 cmd/s) | 5/5 — 62,002 echoes in 30 s (2066.7 cmd/s) |
| `./run_tests.sh test_soak`, no time limit, stopped by a terminal-style SIGINT after 4 min | the runner exited and reaped both its children | — |

Found on the board and fixed in the same window: the runner could not name
its probe on a two-probe host (#36); a suite that had ended by itself, or
produced no result, or was cut short before its summary read as a pass
(#36); `usb_test.sh` guessed its ELF path (#37); and `test_usb_standalone`
never answered `PING` with `PONG` — it compared the packet as read against
three forms, none of them the `PING\r\n` a host sends — and `STATS`
answered in two lines where the host reads one (#37).

Not run: the `display_*` examples — a person at the panel.

### Test Date: 2026-03-30 (post-bugfix re-verification, stm32f4xx-hal 05d999d)

Automated test suite using probe-rs + defmt/RTT. All tests use blocking `stm32f4xx-hal` 0.23.

| Subsystem | Status | Evidence | Tests |
|-----------|--------|----------|-------|
| **LEDs (GPIO)** | PASS | test_led: 16/16 | Individual, all-on/off, rapid toggle, by-color |
| **SDRAM (fast)** | PASS | test_sdram: 10/10 | Checkerboard, address, random, walking-1s, March C, boundary, scattered, end-of-RAM, byte, halfword |
| **SDRAM (exhaustive)** | PASS | test_sdram_full: 13/13 | Walking bits, March C, multi-pass random, byte/halfword |
| **GPIO + Button** | PASS | test_gpio: 5/5 | PA0 input, multi-port output |
| **UART (USART1)** | PASS | test_uart: 4/4 | Init, byte TX, formatted, multi-byte |
| **Timers** | PASS | test_timers: 8/8 | TIM2 1ms, TIM3 50ms, PWM, cancel |
| **DMA** | PASS | test_dma: 5/5 | 64B, 4096B, repeated mem-to-mem, DWT timing check |
| **LCD (DSI/LTDC)** | PASS | test_lcd: 13/13 | SDRAM framebuf, LTDC, DSI, OTM8009A, RGB fills |
| **Touch (FT6X06)** | PASS | test_touch: 5/5 | I2C init, chip ID (0x11), FT6X06 init, TD status, interactive |
| **RNG** | PASS | test_all: 3/3 | Non-zero, uniqueness, consecutive differ |
| **ADC temp sensor** | PASS | test_all: 2/2 | Temperature and Vrefint |
| **All-in-one** | PASS | test_all: 44/44 | Single flash, all suites via Peripherals::steal() |
| **On-screen diag** | PASS | hw_diag: 24/24 | SDRAM, display fills/gradient/text, touch, GPIO, LEDs, timers |
| **Soak test** | BUILT | test_soak: builds clean | Continuous SDRAM stress; no SUMMARY line |
| **USB CDC** | BUILT | test_usb_standalone builds clean | Requires st-flash + USB cable; not run |

### Test Date: 2026-03-25/26

Testing performed during the micronuts porting project (before migration to Embassy).

| Subsystem | Status | Evidence | Notes |
|-----------|--------|----------|-------|
| **SDRAM** | PASS | fmc_sdram_test example verified | 16MB FMC write/read |
| **Display (DSI/LTDC)** | PASS | display_dsi_lcd and display_hello_eg work | NT35510 via DSI, auto-detected panel |
| **Touch (FT6X06)** | PASS | display_touch example works | I2C1, PB8/PB9. LCD panel power (PH7) required before I2C. Phantom touches filtered. |
| **GPIO/LEDs** | PASS | gpio_hal_blinky works | User LEDs cycle correctly |
| **USB CDC** | PASS | usb_cdc_serial echo test works | OTG FS, st-link hal |
| **DSI reads** | FAIL | Probe fails (3/3 retries) | Workaround: skip probe, use ForceNt35510 or known panel type |
| **SDIO** | NOT TESTED | sdio_raw_test exists but not verified on this board | Out of scope for wallet use case |

## Known Issues (all closed)

> **Cross-reference:** See [embassy-stm32f469i-disco/docs/known-issues.md](https://github.com/Amperstrand/embassy-stm32f469i-disco/blob/main/docs/known-issues.md) for consolidated hardware issues affecting both BSPs (DSI reads, FT6X06 phantom touches, probe-rs USB timing).

## Cargo.toml defmt feature gate (FIXED)

**Bug:** `"defmt"` was unconditionally present in `stm32f4xx-hal` features (line 54 of Cargo.toml), making the `defmt` feature gate on line 70 useless. Downstream consumers using `default-features = false` without the `defmt` feature still got defmt compiled into the HAL.

**Fix:** Removed `"defmt"` from the unconditional features list. The `defmt` feature gate (`defmt = ["dep:defmt", "stm32f4xx-hal/defmt"]`) still adds it when the feature is enabled.

**Impact:** Consumers using `default-features = false` without `defmt` now correctly build without defmt in the HAL. Consumers using the `defmt` feature are unaffected. See [issue #23](https://github.com/Amperstrand/stm32f469i-disc/issues/23).

## Key Dependencies

- `stm32f4xx-hal` @ `05d999d` (Amperstrand fork — DSI host, PLLSAI fix)
- `otm8009a` @ `76dcda9` (Amperstrand fork — eh 1.0, edition 2024)
- `nt35510` @ `7d588ef` (Amperstrand fork)
- `ft6x06-rs` @ `fa4b41c` (Amperstrand fork of DogeDark/ft6x06-rs)
- `stm32-fmc` 0.4.0 (SDRAM)
- `embedded-hal` 1.0 (BSP is pure eh 1.0; eh 0.2 exists only as transitive dep of stm32f4xx-hal)

## Migration Notes

An async version using Embassy is available at `embassy-stm32f469i-disco`, which provides the same peripherals (SDRAM, DSI/LTDC/NT35510, FT6X06) and has fixed DSI read issues (RawDsi::read() FIFO flow control). All hardware test evidence above applies to the Embassy BSP as well.

## Upstream Interaction Policy

**NEVER file PRs or issues on upstream projects (stm32-rs, embassy-rs, DougAnderson444, etc.) without human review and approval.** AI-generated bug diagnoses can be confidently wrong. If you find a potential upstream bug:
1. Document your findings in an Amperstrand repo issue first
2. Include all evidence (register dumps, test results, methodology)
3. Let a human decide whether to escalate

This repo is a fork of an upstream BSP. Changes intended for upstream stm32-rs/stm32f4xx-hal or related projects must go through human review first.

See [Amperstrand/micronuts#19](https://github.com/Amperstrand/micronuts/issues/19) for a retrospective on how a confident misdiagnosis wasted upstream maintainer time.

## STM32F469 48MHz Clock Pitfall

**Critical for sync HAL users:** `stm32f4xx-hal`'s `DisplayController::new()` uses `.write()` on PLLSAICFGR, which **destroys PLLSAI_P and PLLSAI_Q dividers**. This zeroes the 48MHz clock source, breaking USB and RNG after display init.

**Fix:** Re-configure PLLSAI after `DisplayController::new()` to restore the dividers, or use embassy BSP which avoids this by configuring PLLSAI through `config.rcc.pllsai`. See Amperstrand/gm65-scanner#47.

**Corrected understanding** (2026-05-07): The 48MHz clock comes from PLLSAI_Q (`divq: DIV8`), not PLLSAI_P. Embassy writes CK48MSEL to DCKCFGR (correct register for F469). DCKCFGR2 does not exist on STM32F469 — the "DCKCFGR2 workaround" was always a no-op. See Amperstrand/embassy-stm32f469i-disco#27 for hardware test evidence.

**On the HAL's canonical line (since `fc4c83e`, 2026-12-20)** `DisplayController::new_dsi()`
writes PLLSAICFGR with `.modify()`, N and R only — it no longer clobbers P and Q. That
does not retire `restore_pllsai_dividers()`: it is the one place this BSP sets them
(P=DIV8, Q=DIV8 — the 48 MHz), so there it configures rather than repairs. Its comment
says both.

## Cross-Project Recurring Patterns

These patterns recur across Amperstrand STM32F469 projects (gm65-scanner, micronuts, microfips, specter-diy, both BSPs). See embassy BSP AGENTS.md for full details.

- **USB CDC + probe-rs interference**: Never use `probe-rs run` during USB testing. Use `st-flash`.
- **FT6X06 phantom touches**: Filter edges with 3px margin. See #17.
- **DSI reads fail**: Use `ForceNt35510` to skip probe. See #12.
- **defmt feature leak**: Must gate `defmt` behind feature flag in embassy deps. See #23.
- **ST-LINK lockout recovery**: `st-flash --connect-under-reset reset`.
- **memory.x correct values**: STM32F469NIHx = 2048K flash, 320K SRAM (not 384K, not 1024K).

## Hardware Testing Checklist

Tests that require the STM32F469I-DISCO board connected via ST-Link.

### Quick re-verification
```bash
./run_tests.sh all        # the suites, read from cargo: ./run_tests.sh --list
```
As of 2026-12-20 the suites are `test_sdram`, `test_touch` and `hw_diag`. Until
that day this page, `run_tests.sh`, the Makefile and `ci.yml` each kept a list of
examples, and each named suites that no longer exist (`test_led`, `test_gpio`,
`test_uart`, `test_timers`, `test_dma`, `test_lcd`, `test_all`, `test_sdram_full`,
`defmt_hse_test`): `all` could not run past its first suite, and CI was red on
`main` from 2026-08-06. No list is kept any more. `scripts/build-examples.sh`
builds every example cargo declares, each in a configuration that satisfies it
(the Makefile and ci.yml call it); `run_tests.sh` takes its suites from cargo —
every example that is not a `display_*` (a person must look), not usb
(st-flash), not explicit-only.

### Not run by `all`

| Example | Command | Duration | What it verifies |
|------|---------|----------|-----------------|
| `test_soak` | `./run_tests.sh test_soak` | hours (stop by hand) | Continuous rotating patterns + bit fade (DRAM retention) on the full 16MB |
| `test_usb_standalone`, `usb_minimal` | `make usb-test` (st-flash; never probe-rs) | ~30s | USB CDC echo |
| `display_*` | `./run_tests.sh display_touch_rgb565`: builds it (release) and prints the `probe-rs run` command, with the probe from the list and the file cargo built — run that line | a person's eyes, or a camera on the panel | the panel, the touch |

On a host with more than one debug probe (the bench host has the F469's
ST-Link and an ESP JTAG), `PROBE_SERIAL=066FFF505567494867224125
./run_tests.sh …` — the serial as `probe-rs list` shows it; the runner looks
it up there and passes `probe-rs` the selector it documents,
`VID:PID:Serial`. Without it the runner refuses and prints `probe-rs list`,
rather than guess which board to flash; so it does for a serial that is
not in the list. On the shared bench the place is held first:
`conwrt-bench`'s `tools/bench_take.py -p f469-specter-film --as
'stm32f469i-disc#<issue>~est=<m>~<purpose>' -- ./run_tests.sh …`.

### Post-change verification triggers
- After a HAL fork bump or a dependency bump: `make check`, then `./run_tests.sh all`
- After lcd.rs changes: `./run_tests.sh hw_diag`, then the `display_*` examples with a person at the panel
- After touch.rs changes: `./run_tests.sh test_touch hw_diag`
- After sdram.rs changes: `./run_tests.sh test_sdram`
- After any src/ change: `make check` first (software-only), then `./run_tests.sh all`
- A run that executed no suite exits 2 and says so.

### USB testing procedure
1. Build: `cargo build --release --example test_usb_standalone --target thumbv7em-none-eabihf`
2. Flash with st-flash (NOT probe-rs): `st-flash write target/thumbv7em-none-eabihf/release/examples/test_usb_standalone.bin 0x08000000`
3. Connect USB cable from board's USB OTG FS port to host PC
4. Run host companion: `python3 tests/host/test_usb_host.py --device /dev/ttyACM0 --duration 60`
5. Or use: `scripts/usb_test.sh`

**Why not probe-rs for USB?** probe-rs halts the CPU periodically for RTT reads, breaking USB timing. The USB test must run standalone with no debug probe interference.

## External posting (owner directive 2026-09-06 — CHANNEL rule)

Agents never post on non-member repos — no `gh` writes (issues, PRs,
comments, reviews, gists), not even with per-text owner sign-off; the
owner does the copy-paste into GitHub themselves. Member orgs (verify:
`gh api user/orgs`; 2026-09-06: Amperstrand, OpenTollGate, net4sats,
FreedomTechFeed) keep the existing owner-gate flow. Read the target
repo CONTRIBUTING/AI policy before drafting anything upstream.
Canonical text: lightning-playground AGENTS.md (standing rule UPDATE
2026-09-06).
