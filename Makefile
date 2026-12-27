# Requires gpasm from gputils. Match the original Intel HEX format and CRLF.
GPASM ?= gpasm

.PHONY: all check clean
all: build/ps2mouse.hex

build/ps2mouse.hex: ps2mouse.asm Makefile
	mkdir -p build
	$(GPASM) -n -w1 -a inhx8m -o $@ $<

check: build/ps2mouse.hex
	cmp ps2mouse.hex $<

clean:
	rm -f build/ps2mouse.hex build/ps2mouse.cod build/ps2mouse.lst
