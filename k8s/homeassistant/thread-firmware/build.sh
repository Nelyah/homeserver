#!/bin/bash -e
bash scripts/bootstrap.sh
cd ot-ti
name=CC1352P2_CC2652P_launchpad_ot_rcp_2025_3_1_srcmatchfix2
CC1352P_2_OTHER=false FW_VERSION=2025.3.1-srcmatchfix2 ./script/build CC1352P_2_LAUNCHXL
/opt/ti/ti-cgt-armllvm_4.0.1.LTS/bin/tiarmobjcopy build/bin/ot-rcp.out --output-target ihex /data/$name.hex
chown $HOST_UID:$HOST_UID /data/$name.hex
echo BUILD_OK
