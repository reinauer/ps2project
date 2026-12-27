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

Neither HEX file includes a PIC configuration word. Verify the oscillator,
watchdog and power-up timer settings for your board before programming.
The file comparisons verify the firmware images only. The reconstructed
build has not been tested on hardware.
