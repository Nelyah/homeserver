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
scripts/build-sonoff-p.sh 2025.3.1-queuefix   # dist/*.hex and dist/*.out (ELF)
```

Flash with `../flash-thread-radio.sh [hex]`. After flashing with cc2538-bsl
the chip stays in the bootloader until an RTS reset or replug.

## Images

| Hex | Source | Status |
| --- | --- | --- |
| `..._queuefix.hex` | firmware `6e95079` (ot-ti `d1cb106`, openthread `49b6e62`) | flashed 2026-10-21 |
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

`crash_test.py` (otbr stopped, pyserial, `/dev/thread`):
`selftest` triggers each crash path and checks for the report and reboot
(0xDEA6, an event burst, must not crash);
`flood <seconds>` sends Spinel requests faster than the RCP answers them.

To decode addresses in a report: `arm-none-eabi-addr2line -f -e dist/<image>.out <pc>`
(builds are reproducible apart from the embedded build date).
