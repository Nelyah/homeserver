# Thread RCP firmware (Sonoff ZBDongle-P 309eb9d5)

Koenkk OpenThread TI RCP 2025.3.1 (launchpad variant) with fixes for RCP
hangs. The source lives in private forks on Forgejo, `rcp-fixes` branch:

- [Nelyah/OpenThread-TexasInstruments-firmware](https://git.nelyah.eu/Nelyah/OpenThread-TexasInstruments-firmware/src/branch/rcp-fixes)
  (top level, submodules point at the two forks below)
- [Nelyah/ot-ti](https://git.nelyah.eu/Nelyah/ot-ti/src/branch/rcp-fixes)
- [Nelyah/openthread](https://git.nelyah.eu/Nelyah/openthread/src/branch/rcp-fixes)

Build:

```sh
git clone -b rcp-fixes --recurse-submodules git@forgejo-ssh.forgejo.svc.k8s.nelyah.eu:Nelyah/OpenThread-TexasInstruments-firmware.git
cd OpenThread-TexasInstruments-firmware
scripts/build-sonoff-p.sh 2025.3.1-bughunt    # dist/*.hex and dist/*.out (ELF)
```

Flash with `../flash-thread-radio.sh [hex]`. After flashing with cc2538-bsl
the chip stays in the bootloader until an RTS reset or replug.

## Images

| Hex | Source | Status |
| --- | --- | --- |
| `..._ackdiag.hex` (not in tree) | ot-ti `diag-ack` `d41a758` (bughunt + ACK counters) | flashed 2026-10-21 09:35 UTC, temporary diagnostic |
| `..._bughunt.hex` | firmware `22fd171` (ot-ti `054a3da`, openthread `49b6e62`) | flashed 2026-10-21, replaced by ackdiag |
| `..._queuefix.hex` | firmware `6e95079` (ot-ti `d1cb106`) | superseded, loses full 256-byte UART chunks |
| `..._crashreport.hex` (git history, `91151e4`) | firmware `875c094` (ot-ti `158aa53`) | crash reporting only, superseded |
| `..._srcmatchfix2.hex` | ot-ti `fa3dd12` + openthread `49b6e62` (built from patches before the forks existed) | hung 2026-10-21 |
| `..._2025_3_1.hex` | upstream 2025.3.1 release | rollback |

## Source-match hang (fixed, 2026-10-08)

The RCP hung when otbr removed a sleepy child from the source-match table
(`PROP_VALUE_REMOVE MAC_SRC_MATCH_EXTENDED_ADDRESSES` never answered):
OpenThread passed an unaligned, unreversed Spinel buffer pointer to the TI
driver, which loads it with `ldrd` (openthread#11257, backported in the
openthread fork), and `radio.c` had the `idx =` precedence bug from
Koenkk/OpenThread-TexasInstruments-firmware#7 (fixed in the ot-ti fork).
`srcmatch_test.py` reproduces it: it inserts and removes extended addresses
75 times and fails if a REMOVE goes unanswered.

## Event queue overflow (fixed, 2026-10-21)

The srcmatchfix2 image hung again (`radio tx timeout`, then `Init()
Failure` until an RTS reset). Every fatal path in the stock firmware is a
silent infinite loop and the chip clears RAM on reset, so the ot-ti fork adds
`src/crash_report.c`: faults, asserts, stack overflow and RF driver errors
send a Spinel `STREAM_LOG` frame that otbr logs as `[C] ... RCP => CRASH ...`
(PC/LR/fault registers or assert file:line, plus 64 stack words), then the
chip resets. A 3 s hardware watchdog (NMI) catches freezes that aren't
faults. Setting PAN ID 0xDEA1..0xDEA6 triggers each path on purpose.

Root cause, reproduced with `crash_test.py flood`: `ot-ti/src/system.c` posts
every UART/radio/alarm/tasklet event from interrupt context into a 16-entry
non-blocking queue and `assert(0 == ret)`s the result. `otPlatUartSend` is a
blocking write, so while the processing task sends a response, events pile
up; once 16 are queued the next `mq_send` fails and the assert spins in the
interrupt forever. The stock image hangs silently under the flood; the
crashreport image reports
`CRASH assert .../system.c:183 platformUartSignal (0 == ret) ipsr=00000015`
(UART0 IRQ) or `system.c:215 platformRadioSignal` and reboots.

Fixed in ot-ti `d1cb106`: signals OR their event bits into a per-command
accumulator and only post when the command has no message queued, so the
queue holds at most one message per command. `platformUartProcess` drains
every buffered UART chunk per wake-up. Before the fix 5 of 6 floods crashed
within 20 s; after it, 3 x 60 s floods ran without a crash. Under the flood
the RCP still drops most input (6 x 256 B UART buffers), which otbr never
gets close to since it waits for replies.

## Review fixes (2026-10-21)

Found by reading `ot-ti/src` after the queue fix, in ot-ti `7027fc2..054a3da`:

- UART: `readLen` was a `uint8_t`, so a read that filled the 256-byte buffer
  (input with no idle gap, e.g. two Spinel frames back to back) was queued
  with length 0 and dropped. `crash_test.py burst` (420-byte writes) lost
  37 of 60 requests per write before, none after.
- UART: draining every queued chunk per wake-up (from the queue fix) never
  returns under continuous input; the watchdog reset the chip during a
  flood once the truncation above stopped dropping chunks. Now one chunk per
  wake-up.
- OpenThread's `OT_ASSERT` is a bare `while (1)` in this build, and the
  SubMac asserts on any error from `otPlatRadioTransmit`/`Receive`. Transmit
  failures are now reported through TxDone instead.
- A transmission requested while an Enh-ACK was being sent (RxTxAck) was
  only started on that ACK's TX_DONE; other exits from RxTxAck lost it and
  the SubMac waited forever (host `radio tx timeout`). Only devices sending
  802.15.4-2015 frames (CSL, Enh-ACK probing) take this path; none of the
  current neighbours do.
- Smaller: ACK scheduling checked the wrong handle, an RX command ending in
  the same callback as a frame was not restarted, the extended address was
  read with `ldrd`, and coalesced radio events for the state being left
  were ignored.

Correction: every image above advertised capability 513 (`MAC_RAW`), not
518 (`OPENTHREAD_LOG_METADATA`), so otbr dropped the crash reports; they only
show in its debug-level Spinel frame dump (`key:STREAM_LOG, level:2,
log:CRASH ...`). Fixed in ot-ti `2f626e3` (log output APP), not flashed yet.

Not fixed: `otPlatTimeGet` wraps every 72 minutes (32-bit µs; only matters
for CSL), incoming frames that requested an ACK stay in the RX queue until
an ACK-done event, faults before `crashReportInit` still spin silently.

## Duplicate received frames (2026-10-21, open)

otbr's `RxDuplicated` is 5-10% of `RxUnicast`: neighbours retransmit frames
we received because they did not get our ACK. The `ackdiag` build counts
inside the RCP: all ACK-requesting frames were 802.15.4-2006 and the radio
core sent exactly one auto ACK per frame (264/264), so the RCP does ACK.
The router table shows the link is asymmetric (LQ Out below LQ In for
0x2000, 0xd000, 0x5c00), and otbr runs at the RCP default TX power of 0 dBm
while the CC2652P can do +20 dBm. Next step: raise the TX power (e.g.
`ot-ctl txpower 10`, not persistent) and compare `RxDuplicated` and LQ Out.

`crash_test.py` (otbr stopped, pyserial, `/dev/thread`):
`selftest` triggers each crash path and checks for the report and reboot
(0xDEA6, an event burst, must not crash);
`flood <seconds>` sends Spinel requests faster than the RCP answers them;
`burst` sends 420-byte writes of requests and expects every one answered;
`tx` transmits 230 raw frames on channel 26 and expects every one reported
done.

To decode addresses in a report: `arm-none-eabi-addr2line -f -e dist/<image>.out <pc>`
(builds are reproducible apart from the embedded build date).
