[![crates.io](https://img.shields.io/crates/v/stm32f469i-disc.svg)](https://crates.io/crates/stm32f469i-disc)
[![License](https://img.shields.io/badge/license-0BSD-blue.svg)](LICENSE-0BSD.txt)

stm32f469i-disc
===============

Board support package for the STM32F469I-DISCOVERY kit.

> **Related BSP:** An async version using Embassy is available at [embassy-stm32f469i-disco](https://github.com/Amperstrand/embassy-stm32f469i-disco).
>
> - **Sync BSP (this repo):** Use for blocking HAL, `stm32f4xx-hal` compatibility, simpler code paths
> - **Async BSP:** Use for Embassy async/await, event-driven applications, multitasking
>
> Plan is to upstream fixes and improvements to stm32f4xx-hal and related crates once testing is complete.

Module Overview
---------------
- `lcd` - Display with auto-detection
- `led` - On-board LEDs
- `sdram` - 16MB SDRAM
- `touch` - FT6X06 controller
- `sdio` - SD card
- `button` - User button
- `usb` - USB OTG FS

Hardware Architecture
---------------------

```mermaid
flowchart TD
    subgraph "STM32F469NIHx MCU"
        USB_OTG["USB OTG FS<br/>PA11/PA12"]
        USART6["USART6 UART<br/>PG14(TX)/PG9(RX)"]
        DSI["DSI Host<br/>LTDC + SDRAM"]
        I2C1["I2C1<br/>PB8(SCL)/PB9(SDA)"]
        FMC["FMC<br/>16MB SDRAM"]
    end
    subgraph "Peripherals"
        GM65["GM65 Scanner<br/>115200 baud"]
        DISPLAY["NT35510 Panel<br/>480x800 DSI"]
        TOUCH["FT6X06 Touch<br/>I2C"]
    end
    USB_OTG -->|USB CDC| HOST["USB Host PC"]
    USART6 ---|"UART"| GM65
    DSI --> DISPLAY
    FMC -->|Framebuffer| DSI
    I2C1 --> TOUCH
```

Board Hardware
--------------
The STM32F469I-DISCO has these on-board peripherals:

| Peripheral | Chip | Interface | BSP Status |
|---|---|---|---|
| 16MB SDRAM | IS42S32400F-6BL | FMC | Supported, tested |
| 4" TFT LCD (480x800) | NT35510/OTM8009A | MIPI DSI + LTDC | Supported, tested |
| Capacitive touch | FT6X06 | I2C1 | Supported, tested |
| USB OTG FS | Built-in | PA11/PA12 | Supported, tested |
| 4 User LEDs | - | GPIO | Supported, tested |
| User button | - | PA0 | Supported, tested |
| MicroSD slot | - | SDIO | Supported, untested |
| Hardware RNG | Built-in | RNG | Supported, tested |
| Internal temp sensor | Built-in | ADC1 | MCU internal, tested |
| SAI Audio DAC | External | SAI | Not implemented |
| 3 MEMS microphones | - | DFSDM | Not implemented |
| 16MB QSPI NOR Flash | - | QUADSPI | Not implemented |

Not on this board: no accelerometer, no gyroscope, no external temperature sensor.

Peripheral Support
------------------
- [x] Green, Orange, Red, Blue user LEDs
- [x] 16MB SDRAM on FMC interface
- [x] NT35510/OTM8009A LCD with DSI interface (auto-detected)
- [x] FT6X06 touch controller (I2C)
- [x] USB OTG FS (CDC-ACM)
- [x] Hardware RNG
- [x] Internal ADC temperature sensor
- [ ] SAI Audio DAC + headphone jack
- [ ] DFSDM MEMS microphones (x3)
- [ ] QSPI NOR Flash

Clock Configuration
-------------------

```mermaid
flowchart LR
    HSE["HSE 8MHz crystal"] --> PLL1["PLL1<br/>x360 /8 = 180MHz SYSCLK"]
    HSE --> PLLSAI["PLLSAI<br/>x384 /8 = 192MHz VCO"]
    PLL1 --> APB["APB1/APB2<br/>45MHz"]
    PLLSAI --> USB48["PLLSAI_P<br/>/8 = 48MHz USB"]
    PLLSAI --> LTDC["PLLSAI_R<br/>/7 = 54.86MHz LTDC"]
    USB48 --> USB["USB OTG FS"]
    LTDC --> DSI["DSI Host"]
```

The STM32F469NIHx runs at 180 MHz SYSCLK from an 8 MHz HSE crystal through PLL1.
PLLSAI provides both the 48 MHz USB clock and the 54.86 MHz LTDC pixel clock.
APB1 and APB2 peripherals run at 45 MHz.

Quick Start
-----------

```toml
[dependencies.stm32f469i-disc]
git = "https://github.com/Amperstrand/stm32f469i-disc"
features = ["defmt"]
```

The default build target is `thumbv7em-none-eabihf` (see `.cargo/config.toml`).

```bash
cargo build --example gpio_hal_blinky
cargo run --example gpio_hal_blinky   # if probe-rs and board are available locally
```

Documentation Links
-------------------
- [USB Guide](docs/USB-GUIDE.md) - USB OTG FS setup and CDC-ACM
- [Pin Consumption](docs/PIN-CONSUMPTION.md) - Which pins SDRAM consumes
- [Display Pixel Formats](docs/DISPLAY-PIXEL-FORMATS.md) - RGB565 vs ARGB8888 tradeoffs
- [SDIO clock speeds](docs/SDIO-CLOCK-SPEEDS.md) - Specs, tradeoffs, and test results table
- [Hardware test plan](docs/HARDWARE-TEST-PLAN.md) - Run all examples on the board and record results

Examples
--------
The list is cargo's. On 2026-04-12 twenty-six examples were consolidated
into eight, and names an earlier revision of this page listed —
`gpio_hal_blinky`, `fmc_sdram_test`, `display_touch`, `usb_cdc_serial`,
`sdio_raw_test`, `sdio_speed_sweep`, and the suites `test_led`, `test_gpio`,
`test_uart`, `test_timers`, `test_dma`, `test_lcd`, `test_sdram_full`,
`test_all` — are not examples any more: `./run_tests.sh <name>` answers
`Unknown example`.

| example | features it needs | what it is |
|---|---|---|
| `hw_diag` | — | on-screen hardware diagnostics: a suite (24 checks) |
| `test_sdram` | — | fast SDRAM spot checks on the 16 MB behind the panel: a suite (10 checks) |
| `test_touch` | — | the touch controller: a suite (5 checks) |
| `test_soak` | — | a continuous SDRAM soak: by name only, no time limit |
| `test_usb_standalone` | — | USB CDC, standalone: `make usb-test`, never through probe-rs |
| `usb_minimal` | — | a minimal USB CDC-ACM echo example |
| `display_dsi_lcd` | — | DSI LCD init and one frame: a rolling gradient; a person at the panel |
| `display_hello_eg` | `framebuffer` | an embedded-graphics draw on the panel |
| `display_regdump` | `framebuffer` | colour bars with a dump of the display's registers |
| `display_touch_argb8888` | `framebuffer,touch` | colour bands and a label in ARGB8888; reports each touch over RTT |
| `display_touch_rgb565` | `framebuffer,touch` | the same in RGB565 |

Building
--------
Build the library and every example cargo declares, each in a configuration
that satisfies it (`make build-all`; `make check` adds clippy and doc):

```bash
make build-all
```

Or build one — release, with the features it needs:

```bash
cargo build --release --target thumbv7em-none-eabihf --example display_hello_eg --features framebuffer
```

Binaries are under `target/thumbv7em-none-eabihf/release/examples/<name>`,
unless a target directory is set in a cargo configuration, as the bench host
has one: `./run_tests.sh <example>` prints where cargo put the one it built.

Running locally
---------------
If the board is connected to this machine and probe-rs is installed,
`cargo run` builds the example and flashes it through the runner set in
`.cargo/config.toml`, then prints its log over RTT:

```bash
cargo run --example display_dsi_lcd
```

The runner names no probe, so this is for a host with one debug probe. On a
host with more, `PROBE_RS_PROBE=<VID:PID:serial> cargo run …` names it.

Testing
-------
Two testing modes are supported:

### Mode 1: Debug Probe Tests (probe-rs + RTT)
Requires an ST-Link probe and `probe-rs` installed.

Run every suite — `hw_diag`, `test_sdram` and `test_touch`, read from cargo
(`./run_tests.sh --list`). Each is flashed and read over RTT; a minute or
two:

    ./run_tests.sh            # the same as ./run_tests.sh all, or make probe-test

By name:

    ./run_tests.sh hw_diag      # 24 checks: the SDRAM, the display's fills and text, the touch controller, the GPIO and LEDs
    ./run_tests.sh test_sdram   # 10 checks
    ./run_tests.sh test_touch   # 5 checks
    ./run_tests.sh test_soak    # the SDRAM soak: no time limit, stopped by hand

Not through it: the `display_*` examples (a person at the panel;
`./run_tests.sh display_hello_eg` builds one and prints the command that
flashes it) and the USB examples (`make usb-test`). On a host with more
than one debug probe, name it: `PROBE_SERIAL=<serial> ./run_tests.sh …`.

Results are saved to `test-results/`.

### Mode 2: USB Standalone Test (no debug probe)
USB CDC timing is sensitive. When probe-rs is attached for RTT logging, it halts
the CPU periodically, causing USB disconnects. For reliable USB testing:

    ./scripts/usb_test.sh [duration_seconds]

This script:
1. Builds `test_usb_standalone` (no RTT, no defmt, no panic_probe)
2. Flashes with `st-flash --connect-under-reset` (not probe-rs)
3. Resets the device
4. Runs `tests/host/test_usb_host.py` to test USB CDC via serial

The Python host test verifies: enumeration, PING/PONG echo, multi-byte echo,
sustained stress, and graceful shutdown.

You can also run the Python test standalone:

    python3 tests/host/test_usb_host.py --device /dev/ttyACM0 --duration 60

### Test Coverage Summary

Run on STM32F469I-DISCO B08 (NT35510 panel) on 2026-12-21; the counts are
that day's, as the runner and the tests printed them (AGENTS.md, "Hardware
Test Evidence").

| Example | Peripherals | Checks | Device | Run by |
|---|---|---|---|---|
| `hw_diag` | SDRAM, display, touch, GPIO, LEDs | 24/24 | PASS | `./run_tests.sh all` |
| `test_sdram` | FMC | 10/10 | PASS | `./run_tests.sh all` |
| `test_touch` | I2C1, FT6X06 | 5/5 | PASS | `./run_tests.sh all` |
| `test_usb_standalone` | USB OTG FS | 5/5 | PASS | `make usb-test` (st-flash) |
| `display_dsi_lcd`, `display_hello_eg`, `display_regdump`, `display_touch_argb8888`, `display_touch_rgb565` | DSI, LTDC (and touch) | — | each drawn on the panel, photographed | `./run_tests.sh <name>`, then the command it prints |
| `test_soak` | SDRAM | continuous | run for 4 min on one of that day's two HAL lines, stopped by hand | by name; no time limit |

### Hardware Test Evidence (2026-03-30)

The record of that day. Eight of its rows name examples that were
consolidated on 2026-04-12; the runs since are in AGENTS.md, "Hardware
Test Evidence".

| Subsystem | Test | Result | Details |
|---|---|---|---|
| LEDs (4x GPIO) | test_led | 16/16 | Individual, all-on/off, rapid toggle, by-color |
| SDRAM (16MB FMC) | test_sdram | 10/10 | Checkerboard, address, random, walking-1s, March C, boundary, scattered, end-of-RAM, byte, halfword |
| SDRAM (exhaustive) | test_sdram_full | 13/13 | Walking bits, March C, multi-pass random, byte/halfword-level |
| GPIO + Button | test_gpio | 5/5 | PA0 input, multi-port output |
| UART (USART1) | test_uart | 4/4 | Init, byte TX, formatted, multi-byte (nb::block!) |
| Timers | test_timers | 8/8 | TIM2 1ms delay, TIM3 50ms delay, PWM, cancel |
| DMA | test_dma | 5/5 | 64B, 4096B, repeated, timing check |
| LCD (DSI/LTDC) | test_lcd | 13/13 | SDRAM framebuf, LTDC init, DSI init, OTM8009A, RGB fills |
| Touch (FT6X06) | test_touch | 5/5 | I2C init, chip ID, FT6X06 init, TD status, interactive |
| RNG | test_all (rng) | 3/3 | Non-zero, uniqueness, consecutive differ |
| ADC temp sensor | test_all (adc) | 2/2 | Temperature and Vrefint reads |
| All-in-one | test_all | 44/44 | Single flash, Peripherals::steal() between suites |
| On-screen diag | hw_diag | 24/24 | SDRAM, display fills/gradient/text, touch, GPIO, LEDs, timers |
| USB CDC | test_usb_standalone | — | Builds clean; requires st-flash + USB cable (not run) |

### How probe-rs output works
Tests output via `defmt` over RTT to the ST-Link debug probe. `probe-rs run`
captures this and prints to the terminal. The format is parseable:

    TEST <name>: PASS
    TEST <name>: FAIL <reason>
    SUMMARY: X/Y passed
    ALL TESTS PASSED

The runner script (`run_tests.sh`) detects `SUMMARY` in the RTT output,
kills probe-rs (since the target loops forever), and parses pass/fail counts.

Credits
-------
Thanks to the authors of [stm32f429i-disc](https://github.com/stm32-rs/stm32f429i-disc.git) and [stm32f407g-disc](https://github.com/stm32-rs/stm32f407g-disc.git) crates for solid starting points.

License
-------

[0-clause BSD license](LICENSE-0BSD.txt).
