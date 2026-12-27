# Requires gpasm from gputils. Match each reference's Intel HEX format and CRLF.
GPASM ?= gpasm
STOCK = build/ps2mouse.hex
U976 = build/U976_PIC16F84.hex

.PHONY: all hese check clean
ifeq ($(HESE),1)
all: hese
else
all: $(STOCK)
endif

hese: $(U976)

$(STOCK): ps2mouse.asm Makefile
	mkdir -p build
	$(GPASM) -n -w1 -a inhx8m -o $@ $<

$(U976): ps2mouse.asm Makefile
	mkdir -p build
	$(GPASM) -n -w1 -a inhx32 -D HESE=1 -o $@ $<

check: $(STOCK) $(U976)
	cmp ps2mouse.hex $(STOCK)
	cmp U976_PIC16F84.hex $(U976)

clean:
	rm -f $(STOCK) $(U976) $(STOCK:.hex=.cod) $(U976:.hex=.cod) \
		$(STOCK:.hex=.lst) $(U976:.hex=.lst)
