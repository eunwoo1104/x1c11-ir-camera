#!/bin/bash
# SPDX-License-Identifier: MIT
# Development probe for the Lattice/Lenovo presence sensors behind Intel ISH
# (hid_sensor_custom). Enables them, logs every input field twice a second and
# tells the user by sound when to sit, leave and come back.
#
#   tools/dev-presence-probe.sh [--rgb] [--gaze] [present_s] [away_s] [back_s]     (asks for sudo)
#
# --gaze only changes the instructions: stay seated and look at the screen,
#        look away, look back (to find the attention fields).
# --rgb  keep the RGB webcam streaming during the run (camera LED on), to see
#        whether the vision chip only reports while a sensor is powered.
#
# Two sources are recorded: polled sysfs values (text log) and the raw input
# reports each sensor pushes to /dev/HID-SENSOR-* (one .bin per sensor; the
# text log has its size as fifo=<bytes>).
# Output: build/presence-probe-<time>.log and .<sensor>.bin (build/ is gitignored).
set -u
RGB=0
MSG1="STAY in front of the camera"; MSG2="LEAVE the camera's view"; MSG3="COME BACK"
while [ $# -gt 0 ]; do
    case "$1" in
        --rgb) RGB=1 ;;
        --gaze) MSG1="LOOK AT the screen"; MSG2="stay seated, LOOK AWAY from the screen"
                MSG3="LOOK AT the screen again" ;;
        *) break ;;
    esac
    shift
done
PRESENT=${1:-10}; AWAY=${2:-15}; BACK=${3:-10}
BASE=/sys/bus/platform/devices
LOG="$(cd "$(dirname "$0")/.." && pwd)/build/presence-probe-$(date +%Y%m%d-%H%M%S).log"
SND=/usr/share/sounds/freedesktop/stereo

decode() { tr ' ' '\n' | awk '$1>31 && $1<127 {printf "%c",$1}'; }
beep() {  # beep <count> <file>
    local i
    for ((i = 0; i < $1; i++)); do
        pw-play "$SND/$2.oga" 2>/dev/null || printf '\a'
    done
}

# Sensor numbers can change between boots: pick them by friendly name.
sensors=()
for d in "$BASE"/HID-SENSOR-2000e1.*.auto; do
    f=$(ls -d "$d"/feature-*-200301 2>/dev/null | head -1)
    [ -n "$f" ] || continue
    name=$(decode < "$f/$(basename "$f")-value" 2>/dev/null)
    case "$name" in
        *Lattice*|*Lenovo*|*Presence*) sensors+=("$d|$name") ;;
    esac
done
if [ ${#sensors[@]} -eq 0 ]; then
    echo "no Lattice/Lenovo/presence sensors found" >&2
    exit 1
fi

set_enable() {  # set_enable 0|1
    local s
    for s in "${sensors[@]}"; do
        echo "$1" | sudo tee "${s%%|*}/enable_sensor" >/dev/null
    done
}
GST_PID=
# Readers started in the background ignore Ctrl+C, and the device can only be
# opened once: a leftover reader makes every later run record nothing.
kill_readers() { sudo pkill -f '^cat /dev/HID-SENSOR-2000e1' 2>/dev/null; }
cleanup() {
    [ -n "$GST_PID" ] && kill "$GST_PID" 2>/dev/null
    kill_readers
    set_enable 0
    echo "sensors disabled; log: $LOG"
}

if systemctl is-active --quiet x1c11-presenced.service 2>/dev/null; then
    echo "x1c11-presenced is running and owns the sensors: sudo systemctl stop x1c11-presenced" >&2
    exit 1
fi
sudo -v || exit 1
mkdir -p "$(dirname "$LOG")"
{
    echo "# $(date -Is) present=$PRESENT away=$AWAY back=$BACK"
    for s in "${sensors[@]}"; do
        d=${s%%|*}
        echo "# sensor $(basename "$d") = ${s#*|}"
        for i in "$d"/input-*; do
            b=$(basename "$i")
            echo "#   $b $(cat "$i/$b-name" 2>/dev/null) size=$(cat "$i/$b-size" 2>/dev/null)"
        done
    done
} > "$LOG"

trap cleanup EXIT
trap 'exit 130' INT TERM
kill_readers
set_enable 1
for s in "${sensors[@]}"; do
    n=$(basename "${s%%|*}")
    sudo timeout $((PRESENT + AWAY + BACK + 8)) cat "/dev/$n" > "${LOG%.log}.$n.bin" 2>/dev/null &
done
if [ $RGB -eq 1 ]; then
    cam=$(grep -l -m1 -x "Intel MIPI Camera" /sys/devices/virtual/video4linux/*/name 2>/dev/null | cut -d/ -f6)
    gst-launch-1.0 -q v4l2src device="/dev/${cam:-video0}" ! fakesink >/dev/null 2>&1 &
    GST_PID=$!
    echo "# rgb stream on" >> "$LOG"
    sleep 2
fi

sample_for() {  # sample_for <phase> <seconds>
    local end=$((SECONDS + $2)) s d i b line
    while [ $SECONDS -lt $end ]; do
        for s in "${sensors[@]}"; do
            d=${s%%|*}
            line="$(date +%T.%N | cut -c1-12) $1 $(basename "$d" | sed 's/HID-SENSOR-2000e1\.//; s/\.auto//')"
            for i in "$d"/input-*; do
                b=$(basename "$i")
                line+=" ${b#input-}=$(cat "$i/$b-value" 2>/dev/null | tr -d '\n')"
            done
            line+=" fifo=$(stat -c %s "${LOG%.log}.$(basename "$d").bin" 2>/dev/null)"
            echo "$line" >> "$LOG"
        done
        sleep 0.5
    done
}

echo "[1/3] $MSG1 for ${PRESENT}s (1 beep)"
beep 1 bell
sample_for present "$PRESENT"
echo "[2/3] $MSG2 for ${AWAY}s (2 beeps)"
beep 2 bell
sample_for away "$AWAY"
echo "[3/3] $MSG3 for ${BACK}s (3 beeps)"
beep 3 bell
sample_for back "$BACK"
beep 1 complete
echo "done"
