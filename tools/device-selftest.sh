#!/bin/zsh
# 在真机上跑自测(Debug 版需已安装，手机需解锁)。结果在 ~/jingtu-shots/device-selftest.txt
# 用法: DEVICE=<设备 UDID> device-selftest.sh   (UDID 用 xcrun devicectl list devices 查)
: ${DEVICE:?请用 DEVICE=<UDID> 指定设备}
OUT=~/jingtu-shots/device-selftest.txt
mkdir -p ~/jingtu-shots; : > $OUT
xcrun devicectl device process launch --console --terminate-existing --device $DEVICE \
  io.github.eddielee214.jingtu -- -JingtuSelfTest > $OUT 2>&1 &
PID=$!
for i in {1..150}; do
  grep -q "SELFTEST SUMMARY" $OUT && break
  kill -0 $PID 2>/dev/null || break
  sleep 1
done
kill $PID 2>/dev/null
grep -E "FAIL|SUMMARY|rror|4016" $OUT | head -40
