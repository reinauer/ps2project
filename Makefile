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
	rm -f build/U976-*.hex build/U976-*.cod build/U976-*.lst
	rm -f $(STOCK) $(U976) $(STOCK:.hex=.cod) $(U976:.hex=.cod) \
		$(STOCK:.hex=.lst) $(U976:.hex=.lst)

# The original targets above never emit configuration words.
OSC ?= RC
RATE ?= 100
MODE ?= tuned
ENHANCED = build/U976-$(OSC)-$(MODE)$(if $(filter simple,$(MODE)),,-$(RATE)).hex
.PHONY: enhanced wheel variants
enhanced: $(ENHANCED)
wheel:
	$(MAKE) enhanced MODE=wheel

$(ENHANCED): enhanced.asm tankmouse.inc Makefile
	@case "$(OSC)" in RC|XT) ;; *) echo 'OSC must be RC or XT'; exit 1;; esac
	@case "$(MODE)" in simple|tuned|wheel) ;; *) echo 'MODE must be simple, tuned or wheel'; exit 1;; esac
	@case "$(RATE)" in 100|200) ;; *) echo 'RATE must be 100 or 200'; exit 1;; esac
	mkdir -p build
	$(GPASM) -n -w1 -D RATE=$(RATE) $(if $(filter XT,$(OSC)),-D XT_CLOCK=1) \
		$(if $(filter simple,$(MODE)),-D SIMPLE=1) $(if $(filter wheel,$(MODE)),-D WHEEL=1) -o $@ $<

variants:
	@set -e; for osc in RC XT; do \
		$(MAKE) enhanced MODE=simple OSC=$$osc; \
		for rate in 100 200; do for mode in tuned wheel; do \
			$(MAKE) enhanced MODE=$$mode RATE=$$rate OSC=$$osc; \
		done; done; \
	done

.PHONY: simulate
simulate: check variants
	python3 simulate.py
