# Thread RCP firmware (Sonoff ZBDongle-P 309eb9d5)

Koenkk OpenThread TI RCP 2025.3.1 (launchpad variant) with the fixes needed
for the RCP not to hang when otbr removes a sleepy child from the
source-match table (`PROP_VALUE_REMOVE MAC_SRC_MATCH_EXTENDED_ADDRESSES`
never answered, otbr exits with `RadioSpinelNoResponse`, the chip stays dead
until an RTS reset or replug):

- `openthread-11257.patch` (apply in `ot-ti/openthread`): upstream
  openthread/openthread#11257. The bundled OpenThread (Jan 2025) passed the
  raw, possibly unaligned Spinel buffer pointer to
  `otPlatRadioClearSrcMatchExtEntry` without the byte-order reversal that
  the add path does. The TI driver loads it with `ldrd`, which faults on an
  unaligned address.
- `ot-ti-radio.patch` (apply in `ot-ti`): fixes the `idx =` precedence bug
  from Koenkk/OpenThread-TexasInstruments-firmware#7, and loads the
  extended address with `memcpy` instead of a `uint64_t *` cast.

The `#7` fix alone still hangs (verified with `srcmatch_test.py`).

Build: clone Koenkk/OpenThread-TexasInstruments-firmware at tag 2025.3.1,
`git submodule update --init --recursive`, apply both patches, copy
`build.sh` to the repo root and run
`docker run --rm -e HOST_UID=$(id -u) -v $(pwd):/data -w /data ubuntu:24.04 bash /data/build.sh`.

`srcmatch_test.py` talks Spinel directly to the radio (otbr stopped,
pyserial, `/dev/thread`): it turns on receive, inserts and removes extended
addresses 75 times and fails if any REMOVE goes unanswered. It RTS-resets
the radio before and after. Channel and PAN ID at the top must match the
network.

The unpatched 2025.3.1 hex is kept for rollback. After flashing with
cc2538-bsl the chip stays in the bootloader until an RTS reset or replug.
