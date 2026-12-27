#!/bin/sh
# orbit-metrics/1 — aggregate counters only, no process names or file paths.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=C
cpu=null ram=null total=null battery=null source=null watts=null gpu=null up=null
system=$(uname -s)
case "$system" in
Darwin)
    cpu=$(top -l 2 -s 1 -n 0 | awk '/CPU usage:/ {idle=$7+0; seen++} END {if (seen>1) printf "%.1f",100-idle}')
    total=$(sysctl -n hw.memsize)
    ram=$(vm_stat | awk -v total="$total" '
        /page size of/ {size=$8}
        /^Pages free:/ {free=$NF}
        /^Pages speculative:/ {spec=$NF}
        END {if(size && total && free!="") printf "%.0f",total-(free+spec)*size}')
    boot=$(sysctl -n kern.boottime | awk '{print $4+0}')
    if [ "$boot" -gt 0 ]; then up=$(($(date +%s) - boot)); fi
    state=$(pmset -g batt)
    case "$state" in
        *"AC Power"*) source='"AC"' ;;
        *"Battery Power"*) source='"Battery"' ;;
        *"UPS Power"*) source='"UPS"' ;;
    esac
    battery=$(printf '%s\n' "$state" | awk -F% 'NF>1 {sub(/^.*[ \t]/,"",$1); print $1; exit}')
    if [ "$source" = '"Battery"' ]; then
        watts=$(ioreg -rc AppleSmartBattery | awk '
            /"Voltage" = / {v=$NF}
            /"InstantAmperage" = / {a=$NF; if(a>1e18) a-=18446744073709551616}
            END {if(v>0 && a<0 && a> -50000) printf "%.1f",-v*a/1e6}')
    fi
    ;;
Linux)
    counters() { awk '/^cpu / {printf "%.0f %.0f\n",$2+$3+$4+$5+$6+$7+$8+$9,$5+$6; exit}' /proc/stat; }
    start=$(counters)
    sleep 1
    cpu=$(counters | awk -v start="$start" '{split(start,s); d=$1-s[1]; if(d>0) printf "%.1f",100*(1-($2-s[2])/d)}')
    total=$(awk '/^MemTotal:/ {printf "%.0f",$2*1024}' /proc/meminfo)
    ram=$(awk -v total="$total" '/^MemAvailable:/ {printf "%.0f",total-$2*1024}' /proc/meminfo)
    up=$(awk '{print int($1)}' /proc/uptime)
    for bat in /sys/class/power_supply/BAT*; do
        [ -r "$bat/capacity" ] || continue
        battery=$(cat "$bat/capacity")
        case "$(cat "$bat/status")" in
            Discharging) source='"Battery"'
                if [ -r "$bat/power_now" ]; then watts=$(awk '{printf "%.1f",$1/1e6}' "$bat/power_now"); fi ;;
            Charging|Full) source='"AC"' ;;
        esac
        break
    done
    if command -v nvidia-smi >/dev/null && command -v timeout >/dev/null; then
        gpu=$(timeout 3 nvidia-smi --query-gpu=power.draw --format=csv,noheader,nounits 2>/dev/null |
            awk '/^[0-9]+([.][0-9]+)?$/ {sum+=$1; n++} END {if(n) printf "%.1f",sum}')
    fi
    ;;
*) exit 1 ;;
esac
disk=$(df -kP / | awk -v os="$system" 'NR==2 {used=(os=="Darwin" ? $2-$4 : $3); printf "%.0f %.0f",used*1024,$2*1024}')
set -- $disk
number() {
    case "$1" in ""|*[!0-9.]*|.*|*.*.*|*.) printf "null" ;; *) printf "%s" "$1" ;; esac
}
printf '{"cpu":%s,"ram":%s,"memory":%s,"disk":%s,"capacity":%s,"battery":%s,"source":%s,"watts":%s,"gpu":%s,"uptime":%s}\n' \
    "$(number "$cpu")" "$(number "$ram")" "$(number "$total")" "$(number "$1")" "$(number "$2")" \
    "$(number "$battery")" "$source" "$(number "$watts")" "$(number "$gpu")" "$(number "$up")"
