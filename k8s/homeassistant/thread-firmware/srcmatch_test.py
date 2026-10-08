"""Exercise the RCP source-match table the way otbr does for sleepy children."""
import sys
import time
from enum import IntEnum

import serial

CHANNEL = 12
PANID = 0xF313
ROUNDS = 25
TIMEOUT = 2.0  # otbr gives up after 2 s


class Cmd(IntEnum):
    RESET = 1
    GET = 2
    SET = 3
    INSERT = 4
    REMOVE = 5
    IS = 6
    INSERTED = 7
    REMOVED = 8


class Prop(IntEnum):
    LAST_STATUS = 0
    NCP_VERSION = 2
    PHY_ENABLED = 0x20
    PHY_CHAN = 0x21
    MAC_15_4_PANID = 0x36
    MAC_RAW_STREAM_ENABLED = 0x37
    MAC_SRC_MATCH_ENABLED = 0x1303
    MAC_SRC_MATCH_EXTENDED_ADDRESSES = 0x1305


class Frame:
    def __init__(self, tid: int, cmd: int, prop: int, value: bytes):
        self.tid = tid
        self.cmd = cmd
        self.prop = prop
        self.value = value

    def __repr__(self) -> str:
        cmd = Cmd(self.cmd).name if self.cmd in Cmd._value2member_map_ else str(self.cmd)
        prop = Prop(self.prop).name if self.prop in Prop._value2member_map_ else hex(self.prop)
        return f"tid={self.tid} {cmd} {prop} {self.value.hex()}"


def fcs16(data: bytes) -> int:
    crc = 0xFFFF
    for b in data:
        crc ^= b
        for _ in range(8):
            crc = (crc >> 1) ^ 0x8408 if crc & 1 else crc >> 1
    return crc ^ 0xFFFF


def pack_uint(n: int) -> bytes:
    out = bytearray()
    while True:
        b = n & 0x7F
        n >>= 7
        if n:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)


def unpack_uint(data: bytes) -> tuple[int, int]:
    n, shift, i = 0, 0, 0
    while True:
        b = data[i]
        n |= (b & 0x7F) << shift
        i += 1
        if not b & 0x80:
            return n, i
        shift += 7


def encode(payload: bytes) -> bytes:
    crc = fcs16(payload)
    raw = payload + bytes([crc & 0xFF, crc >> 8])
    out = bytearray([0x7E])
    for b in raw:
        if b in (0x7E, 0x7D, 0x11, 0x13, 0xF8):
            out += bytes([0x7D, b ^ 0x20])
        else:
            out.append(b)
    out.append(0x7E)
    return bytes(out)


class Rcp:
    def __init__(self, ser: serial.Serial):
        self.ser = ser
        self.buf = bytearray()
        self.tid = 0

    def frames(self, deadline: float):
        while time.monotonic() < deadline:
            self.buf += self.ser.read(self.ser.in_waiting or 1)
            while self.buf.count(0x7E) >= 2:
                start = self.buf.index(0x7E)
                end = self.buf.index(0x7E, start + 1)
                chunk = bytes(self.buf[start + 1:end])
                del self.buf[:end]
                if not chunk:
                    continue
                data, esc = bytearray(), False
                for b in chunk:
                    if esc:
                        data.append(b ^ 0x20)
                        esc = False
                    elif b == 0x7D:
                        esc = True
                    else:
                        data.append(b)
                if len(data) < 4 or fcs16(bytes(data[:-2])) != data[-2] | (data[-1] << 8):
                    continue
                body = bytes(data[:-2])
                cmd = body[1]
                prop, n = unpack_uint(body[2:]) if len(body) > 2 else (0, 0)
                yield Frame(body[0] & 0x0F, cmd, prop, body[2 + n:])

    def request(self, cmd: Cmd, prop: Prop, value: bytes = b"") -> Frame | None:
        self.tid = self.tid % 15 + 1
        tid = self.tid
        self.ser.write(encode(bytes([0x80 | tid, cmd]) + pack_uint(prop) + value))
        start = time.monotonic()
        for frame in self.frames(start + TIMEOUT):
            if frame.tid == tid:
                return frame
        return None


def expect(rcp: Rcp, label: str, cmd: Cmd, prop: Prop, value: bytes, want: Cmd) -> None:
    t0 = time.monotonic()
    reply = rcp.request(cmd, prop, value)
    ms = (time.monotonic() - t0) * 1000
    match reply:
        case None:
            print(f"FAIL {label}: no response within {TIMEOUT}s (RCP hung)", flush=True)
            sys.exit(1)
        case Frame(cmd=c) if c == want:
            print(f"ok   {label}: {reply} ({ms:.1f} ms)", flush=True)
        case _:
            print(f"FAIL {label}: unexpected {reply}", flush=True)
            sys.exit(1)


def hw_reset(ser: serial.Serial) -> None:
    ser.dtr = False
    ser.rts = True
    time.sleep(0.2)
    ser.reset_input_buffer()
    ser.rts = False
    time.sleep(2.0)
    print("boot output:", ser.read(ser.in_waiting or 1).hex(), flush=True)


def main() -> None:
    with serial.Serial("/dev/thread", 460800, timeout=0.05) as ser:
        hw_reset(ser)
        rcp = Rcp(ser)
        expect(rcp, "version", Cmd.GET, Prop.NCP_VERSION, b"", Cmd.IS)
        expect(rcp, "phy on", Cmd.SET, Prop.PHY_ENABLED, b"\x01", Cmd.IS)
        expect(rcp, "channel", Cmd.SET, Prop.PHY_CHAN, bytes([CHANNEL]), Cmd.IS)
        expect(rcp, "panid", Cmd.SET, Prop.MAC_15_4_PANID, PANID.to_bytes(2, "little"), Cmd.IS)
        expect(rcp, "rx on", Cmd.SET, Prop.MAC_RAW_STREAM_ENABLED, b"\x01", Cmd.IS)
        expect(rcp, "srcmatch on", Cmd.SET, Prop.MAC_SRC_MATCH_ENABLED, b"\x01", Cmd.IS)

        addrs = [bytes.fromhex(h) for h in ("be83352acef889f8", "1122334455667788", "a1b2c3d4e5f60718")]
        for r in range(1, ROUNDS + 1):
            for a in addrs:
                expect(rcp, f"r{r} insert {a.hex()}", Cmd.INSERT, Prop.MAC_SRC_MATCH_EXTENDED_ADDRESSES, a, Cmd.INSERTED)
            # remove in a different order than inserted, so entries are not always at index 0
            for a in (addrs[1], addrs[0], addrs[2]):
                expect(rcp, f"r{r} remove {a.hex()}", Cmd.REMOVE, Prop.MAC_SRC_MATCH_EXTENDED_ADDRESSES, a, Cmd.REMOVED)
        expect(rcp, "version after", Cmd.GET, Prop.NCP_VERSION, b"", Cmd.IS)
        print(f"PASS: {ROUNDS * len(addrs)} extended REMOVEs answered, RCP alive", flush=True)
        hw_reset(ser)


main()
