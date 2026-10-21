"""Check the crash-report firmware and try to overflow the RCP event queue.

selftest: trigger every crash path through the 0xDEAx PAN IDs and check that
          each one sends a "CRASH ..." STREAM_LOG frame and reboots the chip.
flood:    put the radio in receive on the mesh channel and send Spinel
          requests faster than the RCP answers them.
burst:    send many requests in one write (more than the RCP's 256-byte UART
          read buffer) and check that every one is answered.
tx:       transmit raw frames (broadcast, and unicast to a missing node so
          they end with NoAck) on an unused channel and check that every
          transmission is reported done.
"""
import sys
import threading
import time
from enum import Enum, IntEnum

import serial

CHANNEL = 12
PANID = 0xF313
TEST_CHANNEL = 26  # not used by the mesh
TEST_PANID = 0x7E57
CAP_OPENTHREAD_LOG_METADATA = 518  # 513 is MAC_RAW
RESET_STATUSES = range(112, 129)


class Cmd(IntEnum):
    RESET = 1
    GET = 2
    SET = 3
    IS = 6


class Prop(IntEnum):
    LAST_STATUS = 0
    NCP_VERSION = 2
    CAPS = 5
    PHY_ENABLED = 0x20
    PHY_CHAN = 0x21
    MAC_15_4_PANID = 0x36
    MAC_RAW_STREAM_ENABLED = 0x37
    STREAM_RAW = 0x71
    STREAM_LOG = 0x74


class Mode(Enum):
    SELFTEST = "selftest"
    FLOOD = "flood"
    BURST = "burst"
    TX = "tx"


class Frame:
    def __init__(self, tid: int, cmd: int, prop: int, value: bytes):
        self.tid = tid
        self.cmd = cmd
        self.prop = prop
        self.value = value


class SelfTest:
    """expect is the report's prefix, or None when the RCP must survive."""

    def __init__(self, panid: int, name: str, expect: str | None):
        self.panid = panid
        self.name = name
        self.expect = expect


SELF_TESTS = [
    SelfTest(0xDEA1, "hard fault (INVSTATE branch)", "CRASH hardfault"),
    SelfTest(0xDEA2, "spin with interrupts off", "CRASH nmi/watchdog"),
    SelfTest(0xDEA3, "assert", "CRASH assert"),
    SelfTest(0xDEA4, "RF driver error callback", "CRASH rf-error"),
    SelfTest(0xDEA5, "spin in processing task", "CRASH nmi/watchdog"),
    SelfTest(0xDEA6, "event burst (must not crash)", None),
]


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


def request(tid: int, cmd: Cmd, prop: Prop, value: bytes = b"") -> bytes:
    return encode(bytes([0x80 | tid, cmd]) + pack_uint(prop) + value)


class Rcp:
    """Reads frames in a background thread so the RCP's output never backs up."""

    def __init__(self, ser: serial.Serial):
        self.ser = ser
        self.buf = bytearray()
        self.lock = threading.Lock()
        self.frames: list[tuple[float, Frame]] = []
        self.running = True
        self.thread = threading.Thread(target=self._reader, daemon=True)
        self.thread.start()

    def _reader(self) -> None:
        while self.running:
            self.buf += self.ser.read(self.ser.in_waiting or 1)
            while self.buf.count(0x7E) >= 2:
                start = self.buf.index(0x7E)
                end = self.buf.index(0x7E, start + 1)
                chunk = bytes(self.buf[start + 1:end])
                del self.buf[:end]
                frame = decode(chunk)
                if frame is not None:
                    with self.lock:
                        self.frames.append((time.monotonic(), frame))

    def take(self) -> list[tuple[float, Frame]]:
        with self.lock:
            out, self.frames = self.frames, []
        return out

    def wait_for(self, tid: int, timeout: float = 2.0) -> Frame | None:
        deadline = time.monotonic() + timeout
        seen: list[tuple[float, Frame]] = []
        while time.monotonic() < deadline:
            for t, f in self.take():
                if f.tid == tid:
                    return f
                seen.append((t, f))
            time.sleep(0.005)
        return None

    def stop(self) -> None:
        self.running = False
        self.thread.join()


def decode(chunk: bytes) -> Frame | None:
    if not chunk:
        return None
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
        return None
    body = bytes(data[:-2])
    prop, n = unpack_uint(body[2:]) if len(body) > 2 else (0, 0)
    return Frame(body[0] & 0x0F, body[1], prop, body[2 + n:])


def describe(frame: Frame) -> str | None:
    match frame:
        case Frame(cmd=Cmd.IS, prop=Prop.STREAM_LOG):
            return "LOG " + frame.value.split(b"\0")[0].decode(errors="replace")
        case Frame(cmd=Cmd.IS, prop=Prop.LAST_STATUS) if unpack_uint(frame.value)[0] in RESET_STATUSES:
            return f"RESET status={unpack_uint(frame.value)[0]}"
        case _:
            return None


def hw_reset(ser: serial.Serial) -> None:
    ser.dtr = False
    ser.rts = True
    time.sleep(0.2)
    ser.reset_input_buffer()
    ser.rts = False
    time.sleep(2.0)


def call(rcp: Rcp, cmd: Cmd, prop: Prop, value: bytes = b"") -> Frame:
    rcp.ser.write(request(1, cmd, prop, value))
    reply = rcp.wait_for(1)
    if reply is None:
        print(f"FAIL: no reply to {cmd.name} {prop.name}", flush=True)
        sys.exit(1)
    return reply


def check_caps(rcp: Rcp) -> None:
    value = call(rcp, Cmd.GET, Prop.CAPS).value
    caps, i = [], 0
    while i < len(value):
        n, used = unpack_uint(value[i:])
        caps.append(n)
        i += used
    version = call(rcp, Cmd.GET, Prop.NCP_VERSION).value.split(b"\0")[0].decode()
    print(f"version: {version}", flush=True)
    print(f"log metadata cap advertised: {CAP_OPENTHREAD_LOG_METADATA in caps}", flush=True)


def watch(rcp: Rcp, seconds: float, since: float) -> list[tuple[float, str]]:
    events = []
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        for t, f in rcp.take():
            text = describe(f)
            if text is not None:
                events.append((t - since, text))
                print(f"  +{t - since:6.3f}s {text}", flush=True)
        time.sleep(0.02)
    return events


def selftest(ser: serial.Serial, rcp: Rcp) -> None:
    check_caps(rcp)
    print("idle 20s, expecting no watchdog report:", flush=True)
    idle = watch(rcp, 20, time.monotonic())
    print("PASS idle" if not idle else "FAIL idle: unexpected output", flush=True)

    for test in SELF_TESTS:
        print(f"{test.name} (panid {test.panid:#06x}):", flush=True)
        # The PAN ID can only be set with the radio enabled.
        call(rcp, Cmd.SET, Prop.PHY_ENABLED, b"\x01")
        t0 = time.monotonic()
        ser.write(request(2, Cmd.SET, Prop.MAC_15_4_PANID, test.panid.to_bytes(2, "little")))
        events = watch(rcp, 6, t0)
        match test.expect:
            case None:
                ser.write(request(3, Cmd.GET, Prop.NCP_VERSION))
                alive = rcp.wait_for(3) is not None
                ok = alive and not events
                print(f"{'PASS' if ok else 'FAIL'} {test.name}: alive={alive} output={len(events)}", flush=True)
            case prefix:
                crashed = any(text.startswith(f"LOG {prefix}") for _, text in events)
                rebooted = any(text.startswith("RESET") for _, text in events)
                ok = crashed and rebooted
                print(f"{'PASS' if ok else 'FAIL'} {test.name}: report={crashed} reboot={rebooted}", flush=True)
        time.sleep(1)


def flood(ser: serial.Serial, rcp: Rcp, seconds: float) -> None:
    check_caps(rcp)
    for prop, value in (
        (Prop.PHY_ENABLED, b"\x01"),
        (Prop.PHY_CHAN, bytes([CHANNEL])),
        (Prop.MAC_15_4_PANID, PANID.to_bytes(2, "little")),
        (Prop.MAC_RAW_STREAM_ENABLED, b"\x01"),
    ):
        call(rcp, Cmd.SET, prop, value)
    print(f"radio receiving on channel {CHANNEL}; flooding NCP_VERSION requests for {seconds:.0f}s", flush=True)

    t0 = time.monotonic()
    sent = 0
    replies = 0
    rx_frames = 0
    events: list[tuple[float, str]] = []
    while time.monotonic() - t0 < seconds and not events:
        ser.write(request(sent % 15 + 1, Cmd.GET, Prop.NCP_VERSION))
        sent += 1
        for t, f in rcp.take():
            match f:
                case Frame(cmd=Cmd.IS, prop=Prop.NCP_VERSION):
                    replies += 1
                case Frame(cmd=Cmd.IS, prop=Prop.STREAM_RAW):
                    rx_frames += 1
                case _:
                    text = describe(f)
                    if text is not None:
                        events.append((t - t0, text))
    events += watch(rcp, 5, t0)
    print(f"sent {sent} requests, {replies} replies, {rx_frames} radio frames received", flush=True)
    for t, text in events:
        print(f"  +{t:6.3f}s {text}", flush=True)
    ser.write(request(1, Cmd.GET, Prop.NCP_VERSION))
    alive = rcp.wait_for(1) is not None
    match (bool(events), alive):
        case (True, _):
            print("RESULT: crash reported", flush=True)
        case (False, False):
            print("RESULT: RCP hung silently", flush=True)
        case (False, True):
            print("RESULT: no crash", flush=True)


def burst(ser: serial.Serial, rcp: Rcp, rounds: int = 5, per_round: int = 60) -> None:
    check_caps(rcp)
    one = request(1, Cmd.GET, Prop.PHY_CHAN)
    print(f"{rounds} rounds of {per_round} requests, {per_round * len(one)} bytes per write", flush=True)
    lost = 0
    for n in range(rounds):
        ser.write(b"".join(request(i % 15 + 1, Cmd.GET, Prop.PHY_CHAN) for i in range(per_round)))
        time.sleep(1.0)
        replies = sum(1 for _, f in rcp.take() if f.cmd == Cmd.IS and f.prop == Prop.PHY_CHAN)
        lost += per_round - replies
        print(f"  round {n}: {replies}/{per_round} answered", flush=True)
    print(f"RESULT: {'PASS' if lost == 0 else 'FAIL'} burst, {lost} requests unanswered", flush=True)


class TxKind(Enum):
    BROADCAST = "broadcast"
    UNICAST = "unicast"


def mac_frame(kind: TxKind, seq: int) -> bytes:
    src = bytes.fromhex("0102030405060708")
    match kind:
        case TxKind.BROADCAST:
            fcf, dst = 0xD841, 0xFFFF  # data, PAN ID compression, short dst, ext src
        case TxKind.UNICAST:
            fcf, dst = 0xD861, 0x1234  # same with ACK request, to a node that isn't there
    psdu = fcf.to_bytes(2, "little") + bytes([seq]) + TEST_PANID.to_bytes(2, "little") + dst.to_bytes(2, "little")
    return psdu + src + b"test" + b"\0\0"  # FCS is filled in by the radio


def tx(ser: serial.Serial, rcp: Rcp, counts: tuple[int, int] = (200, 30)) -> None:
    check_caps(rcp)
    for prop, value in (
        (Prop.PHY_ENABLED, b"\x01"),
        (Prop.PHY_CHAN, bytes([TEST_CHANNEL])),
        (Prop.MAC_15_4_PANID, TEST_PANID.to_bytes(2, "little")),
        (Prop.MAC_RAW_STREAM_ENABLED, b"\x01"),
    ):
        call(rcp, Cmd.SET, prop, value)
    ok = True
    for kind, count in zip(TxKind, counts):
        statuses: list[int] = []
        for seq in range(count):
            psdu = mac_frame(kind, seq & 0xFF)
            rcp.ser.write(request(4, Cmd.SET, Prop.STREAM_RAW, len(psdu).to_bytes(2, "little") + psdu + bytes([TEST_CHANNEL])))
            reply = rcp.wait_for(4, timeout=1.0)
            match reply:
                case Frame(cmd=Cmd.IS, prop=Prop.LAST_STATUS):
                    statuses.append(unpack_uint(reply.value)[0])
                case _:
                    statuses.append(-1)
        missing = statuses.count(-1)
        summary = ", ".join(f"status {s}: {statuses.count(s)}" for s in sorted(set(statuses)))
        print(f"  {kind.value}: {count} sent, {summary}", flush=True)
        ok = ok and missing == 0
    ser.write(request(1, Cmd.GET, Prop.NCP_VERSION))
    alive = rcp.wait_for(1) is not None
    print(f"RESULT: {'PASS' if ok and alive else 'FAIL'} tx, alive={alive}", flush=True)


def main() -> None:
    mode = Mode(sys.argv[1])
    with serial.Serial("/dev/thread", 460800, timeout=0.01) as ser:
        hw_reset(ser)
        rcp = Rcp(ser)
        match mode:
            case Mode.SELFTEST:
                selftest(ser, rcp)
            case Mode.FLOOD:
                flood(ser, rcp, float(sys.argv[2]) if len(sys.argv) > 2 else 60)
            case Mode.BURST:
                burst(ser, rcp)
            case Mode.TX:
                tx(ser, rcp)
        rcp.stop()
        hw_reset(ser)


main()
