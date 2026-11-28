#!/bin/zsh
# 在 Mac 上用 iPhone 17 Pro 模拟器跑净图(Debug)。先在 WSL rsync 源码到 ~/jingtu。
# 用法:
#   sim.sh build                          只编译 + 安装
#   sim.sh selftest                       跑自测，输出到 ~/jingtu-shots/selftest.txt
#   sim.sh shot <名字> <light|dark> [启动参数…]   截图到 ~/jingtu-shots/<名字>-<模式>.png
SIM=DFB23B04-44B4-46C9-9B6C-D90AA09DFEA9
BID=io.github.eddielee214.jingtu
cd ~/jingtu; mkdir -p ~/jingtu-shots
build() {
  xcodebuild -project Jingtu.xcodeproj -scheme Jingtu -configuration Debug -sdk iphonesimulator \
    -destination "id=$SIM" -derivedDataPath build/sim build -quiet 2>&1 | grep -E "error" 
  xcrun simctl boot $SIM 2>/dev/null
  xcrun simctl install $SIM build/sim/Build/Products/Debug-iphonesimulator/Jingtu.app
}
case $1 in
  build) build ;;
  selftest)
    build
    xcrun simctl launch --console-pty --terminate-running-process $SIM $BID -JingtuSelfTest > ~/jingtu-shots/selftest.txt 2>&1 &
    PID=$!
    for i in {1..120}; do grep -q "SELFTEST SUMMARY" ~/jingtu-shots/selftest.txt 2>/dev/null && break; sleep 1; done
    kill $PID 2>/dev/null
    grep SELFTEST ~/jingtu-shots/selftest.txt ;;
  shot)
    NAME=$2; MODE=${3:-light}; shift 3
    xcrun simctl boot $SIM 2>/dev/null
    xcrun simctl ui $SIM appearance $MODE
    xcrun simctl status_bar $SIM override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 2>/dev/null
    xcrun simctl launch --terminate-running-process $SIM $BID "$@" >/dev/null
    sleep ${WAIT:-7}
    xcrun simctl io $SIM screenshot ~/jingtu-shots/$NAME-$MODE.png >/dev/null 2>&1 && echo "shot $NAME-$MODE" ;;
esac
