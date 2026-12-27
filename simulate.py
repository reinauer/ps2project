"""Exercise the built PIC images with PS/2 pin stimuli in gpsim."""
from pathlib import Path
import re
import subprocess
import tempfile


class Bus:
    def __init__(self, half=40):
        self.half = half
        self.edges = {"porta0": [], "porta1": [], "portb1": []}
        self.checks = {}
        self.time = 1000

    def check(self, at, **registers):
        self.checks.setdefault(at, {}).update(registers)

    def clocks(self):
        for i in range(11):
            t = self.time + 2 * i * self.half
            self.edges["porta0"].extend([(t, 0), (t + self.half, 1)])
            yield t

    def frame(self, value, corrupt=False):
        bits = [(value >> i) & 1 for i in range(8)]
        parity = (1 ^ (sum(bits) & 1)) ^ corrupt
        for t, bit in zip(self.clocks(), [0, *bits, parity, 1]):
            self.edges["porta1"].append((t - 14, bit))
        self.time += 1200

    def command(self, value, ack=0xfa):
        # Host pulls data low for start, then releases clock. Inspect
        # direction rather than latch, since a high is high-impedance.
        self.time += 400
        self.check(self.time - 70, trisa=0x1d)
        bits = [(value >> i) & 1 for i in range(8)]
        for t, bit in zip(self.clocks(), [*bits, 1 ^ (sum(bits) & 1), 1, 1]):
            self.check(t + self.half - 3, trisa=0x1d | bit << 1)
        self.edges["porta1"].extend([(t - 10, 0), (t + self.half + 10, 1)])
        self.time += 1100
        self.frame(ack)

    def startup(self, mode, rate=100, mouse_id=3):
        self.frame(0xaa)
        self.frame(0)
        if mode == "wheel":
            for value in [0xf3, 200, 0xf3, 100, 0xf3, 80, 0xf2]:
                self.command(value)
            self.frame(mouse_id)
        if mode != "simple":
            for value in [0xe8, 3, 0xe6, 0xf3, rate]:
                self.command(value)
        self.command(0xf4)
        self.check(self.time, trisa=31, trisb=2 if mode == "wheel" else 0)

    def packet(self, *values):
        for value in values:
            self.frame(value)
        self.time += 700

    def poll(self, expected, resting, remaining):
        self.time += 100
        self.edges["portb1"].extend([(self.time, 0), (self.time + 100, 1)])
        self.check(self.time + 36, portb=expected & ~2)
        self.time += 500
        self.check(self.time, portb=resting, scroll=remaining, trisa=31)

    def run(self, name):
        lines = []
        for pin, edges in self.edges.items():
            values = ", ".join(f"{t},{v}" for t, v in (edges or [(9999999, 0)]))
            lines += [f"node n{pin}",
                      f"stimulus asy initial_state 1 {{ {values} }} name s{pin} end",
                      f"attach n{pin} {pin} s{pin}"]
        expected = []
        for t, values in sorted(self.checks.items()):
            lines += [f"break c {t}", "run", *values]
            expected.extend((t, k, v) for k, v in values.items())
        with tempfile.TemporaryDirectory() as tmp:
            script = Path(tmp) / 'bus.stc'
            script.write_text('\n'.join(lines + ['quit', '']))
            out = subprocess.check_output(
                ['gpsim', '-i', f'build/U976-{name}.cod', '-I', str(script)],
                timeout=10, stderr=subprocess.STDOUT).decode(errors='replace')
        results = re.findall(r'\b(trisa|trisb|portb|scroll|pins|flags) = 0x([0-9a-fA-F]+)', out)
        assert len(results) == len(expected), (name, len(results), len(expected), out[-500:])
        for (t, register, want), (key, got) in zip(expected, results):
            assert (key, int(got, 16)) == (register, want), (
                name, self.half, t, register, hex(want), key, got)
        print(name, self.half, 'cycles per half-clock:', len(expected), 'checks passed')


for osc, config in [('RC', 'F33F7E'), ('XT', 'F13F80')]:
    for mode, rate in [('simple', 100), ('tuned', 100), ('tuned', 200),
                       ('wheel', 100), ('wheel', 200)]:
        name = f'{osc}-{mode}' + ('' if mode == 'simple' else f'-{rate}')
        assert ':02400E00' + config in Path(f'build/U976-{name}.hex').read_text()
        bus = Bus(26 if osc == 'RC' else 30)
        bus.startup(mode, rate)
        z = [0] if mode == 'wheel' else []
        bus.packet(8, 1, 1, *z)
        bus.check(bus.time, portb=0xe7)
        bus.packet(0x38, 255, 255, *z)
        bus.check(bus.time, portb=0xff)
        if z:
            bus.packet(8, 0, 0, 0xfe)
            bus.poll(0xf2, 0xff, 255)
            bus.poll(0xf2, 0xff, 0)
            bus.poll(0xff, 0xff, 0)
            bus.packet(8, 1, 1, 1)
            bus.poll(0xe6, 0xe7, 0)
            bus.packet(12, 0, 0, 0)
            bus.poll(0xa7, 0xe7, 0)
        else:
            bus.packet(15, 0, 0)
            bus.check(bus.time, portb=0xbc)
        bus.run(name)

# A non-wheel mouse keeps three-byte framing after the ID query.
bus = Bus()
bus.startup('wheel', mouse_id=0)
bus.packet(9, 0, 0)
bus.check(bus.time, portb=0xbf)
bus.run('RC-wheel-100')

# A corrupted data frame or incomplete packet must release held buttons,
# issue a reset, recognize BAT/ID, then pass motion again.
for corrupt in [True, False]:
    bus = Bus()
    bus.startup('simple')
    bus.packet(9, 0, 0)
    bus.check(bus.time, portb=0xbf)
    start = bus.time
    bus.frame(8, corrupt=corrupt)
    bus.check(start + 27000, portb=0xff, trisa=31)
    bus.time = start + 105000 + (0 if corrupt else 20500)
    bus.command(0xff)
    bus.startup('simple')
    bus.packet(8, 1, 0)
    bus.check(bus.time, portb=0xef)
    bus.run('RC-simple')

# Rejected wheel negotiation: force a reset and then only F4. A fresh
# standard packet must not be interpreted as an incomplete wheel packet.
bus = Bus()
bus.frame(0xaa)
bus.frame(0)
bus.command(0xf3, ack=0xfe)
bus.time += 104000
bus.command(0xff)
bus.startup('simple')
bus.check(bus.time, trisb=2)
bus.packet(8, 1, 0)
bus.check(bus.time, portb=0xef)
bus.run('RC-wheel-100')

# A stuck-low poll must time out without draining pending wheel events.
bus = Bus()
bus.startup('wheel')
bus.packet(8, 0, 0, 1)
bus.edges['portb1'].extend([(bus.time, 0), (bus.time + 8000, 1)])
bus.check(bus.time + 5000, scroll=1, trisa=31, portb=0xfd)
bus.time += 9000
bus.poll(0xe6, 0xff, 0)
bus.run('RC-wheel-100')

# Every initial Gray phase must return to exactly the same pointer position.
# Decode expected wheel pin levels separately from the PIC reply table.
bus = Bus()
bus.startup('wheel')
for y in range(4):
    for x in range(4):
        state = 0xc3 | [0x14, 0x04, 0, 0x10][x] | [0x28, 0x20, 0, 0x08][y]
        for delta, code in [(1, 9), (255, 10)]:
            bus.packet(8, 0, 0, delta)
            bus.check(bus.time, portb=state)
            response = 0xfe
            for bit, pin in enumerate([4, 2, 5, 3]):
                if code & (1 << bit):
                    response &= ~(1 << pin)
            bus.poll(response, state, 0)
        bus.packet(8, 1, 0, 0)
    bus.packet(8, 0, 1, 0)
bus.check(bus.time, portb=0xff)
bus.run('XT-wheel-100')
