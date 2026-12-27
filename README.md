# PS/2 mouse adapter for the Amiga

This repository builds N. Baricevic’s original PIC mouse converter and the
A4000TX U976 variant from a single assembly source. The [original Aminet
archive](https://aminet.net/package/docs/hard/mouseps2) is included
[unchanged](mouseps2.lha), along with the [schematic](ps2mouse.png) and
[original documentation and terms](ps2mouse.txt). The author describes the
project as freeware, prohibits commercial exploitation and asks distributors
to include the complete archive.

## Build

Install Make and gpasm from gputils (tested with 1.5.2).

| Command | Result |
| --- | --- |
| `make` | Original firmware in `build/ps2mouse.hex` |
| `make HESE=1` or `make hese` | A4000TX firmware in `build/U976_PIC16F84.hex` |
| `make check` | Build both and compare each byte for byte with its reference HEX |

## A4000TX changes

The HESE startup sequence was reconstructed from the U976 PIC16F84 image.
It requests 8 counts/mm resolution, 1:1 scaling and 200 reports per second
before enabling data reporting. It checks for a mouse acknowledgement after
each command and parameter. The original packet handling, pin assignments
and quadrature output routines are unchanged.

Neither reference HEX file includes a PIC configuration word. Verify the oscillator,
watchdog and power-up timer settings for your board before programming.
The file comparisons verify the firmware images only. The reconstructed
build has not been tested on hardware.

## Enhanced U976 firmware

[enhanced.asm](enhanced.asm) is a separate implementation for A4000TX U976.
It leaves the two reference images above unchanged. **Tested in simulation
only.** Record the original configuration before erasing a working PIC.

Choose the clock to match the components fitted on your board. All enhanced
images include a configuration word with the watchdog and code protection
off and the power-up timer on.

| Board circuit | Make option | Configuration |
| --- | --- | --- |
| External resistor and capacitor, no crystal | `OSC=RC` (default) | `0x3FF3` |
| 4 MHz crystal at Y976 | `OSC=XT` | `0x3FF1` |

The PIC16F84 requires external clock components even in RC mode. The timing
assumes approximately 3.4–4 MHz. See the [PIC datasheet](https://ww1.microchip.com/downloads/en/DeviceDoc/35007C.pdf).

| Build example | Output in build/ | Initialization after mouse self-test |
| --- | --- | --- |
| `make enhanced MODE=simple` | U976-RC-simple.hex | Enable reporting only (F4) |
| `make enhanced` | U976-RC-tuned-100.hex | 8 counts/mm, 1:1, 100 Hz |
| `make enhanced OSC=XT RATE=200` | U976-XT-tuned-200.hex | Hese settings, 200 Hz |
| `make wheel` | U976-RC-wheel-100.hex | IntelliMouse negotiation and tuned settings |
| `make wheel OSC=XT RATE=200` | U976-XT-wheel-200.hex | Same for XT, 200 Hz |

Start with simple mode to check basic compatibility. Rate selection applies
only to tuned and wheel modes. It requests a sample rate from the mouse.
It cannot guarantee that throughput during large movements.

All enhanced modes validate PS/2 framing, odd parity and command replies.
Each partial frame has a clock timeout. On failure the firmware releases
the bus and buttons, backs off, sends reset (FF) and waits for a new
self-test. Idle silence is legal. Motion uses one PORTB write per step,
advancing both moving axes together until the shorter displacement is
complete. An overflow flag discards displacement on that axis.

### Experimental vertical wheel

Use a PS/2 IntelliMouse-compatible mouse and the Amiga
[TankMouse driver from Aminet](https://aminet.net/package/driver/input/TankMouse).
The [driver source reviewed here](https://github.com/sq7bti/AmigaMouse/blob/5eeaf2c9c1bac6b0b28f7ea297c208401c498926/vbrserver.s)
polls the middle-button line once per vertical blank. Do not run another
mouse-port driver at the same time. Ordinary three-button builds drive RB1
as an output, so **stop TankMouse before switching to a non-wheel image**.

* The mouse is sent the 200, 100, 80 sample-rate sequence followed by
  Read ID. ID 03 selects four-byte packets. ID 00 keeps three-byte packets.
  Failed negotiation triggers a reset and a basic F4-only retry.
* The wheel build always leaves RB1 as an input. It requires a bidirectional
  path from Amiga POT0X (DE9 pin 5) to RB1 (PIC pin 7) and a high idle level.
  Confirm this on your board. A one-way buffer can prevent polling.
* The firmware accumulates signed vertical motion and reports one step per
  accepted query. During the strobe it uses temporary quadrature states
  for up (0xA) and down (0x9), marks the reply on RB0, then retraces the
  phase transitions. RB6 conveys middle-click state during the query.
  The referenced driver's default build disables middle-click reporting.
  For normal middle-click without a driver use simple or tuned mode.
* Polls can be missed during PS/2 transfers or pointer motion. Scroll deltas
  are combined, so opposite steps may cancel. Continuous movement, fast
  CPUs, held buttons and input timing need hardware testing. No horizontal
  scrolling or extra buttons are implemented.

### Verification

`make variants` builds all ten images. `make simulate` additionally checks
the two historical images and runs [simulate.py](simulate.py) with Python 3
and gpsim (tested with gpasm 1.5.2 and gpsim 0.32.1). The tests inject PS/2
clock and data signals and simulated Amiga queries. They check transmitted
bits, configuration words, motion, buttons, reset recovery, wheel fallback,
stuck polls and both wheel directions from all 16 starting phases.

On hardware, first verify ordinary motion, diagonals, reversals and buttons.
For wheel testing, cold boot with the mouse attached, start TankMouse,
then check for raw keys 0x7A and 0x7B in RawKeys without pointer drift.
Use the driver's VREV option if the direction is reversed. A logic analyzer
can confirm the RB1 query and RB0 valid pulse. The simulator cannot verify
board routing, actual oscillator frequency or when the Amiga samples JOY0DAT.
