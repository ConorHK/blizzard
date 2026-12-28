#!/usr/bin/env bash

# Prints the Logitech mouse's charge from Solaar as JSON, or nothing while it sleeps.

line=$(solaar show 2>/dev/null | grep -a -m1 -E '^ +Battery: [0-9]+%' || true)
if [[ $line =~ Battery:\ ([0-9]+)%,\ BatteryStatus\.([A-Z_]+) ]]; then
    capacity=${BASH_REMATCH[1]}
    status=${BASH_REMATCH[2]}
    prefix=m
    class=good
    if [ "$capacity" -le 15 ]; then
        class=critical
    elif [ "$capacity" -le 30 ]; then
        class=warning
    fi
    if [[ $status =~ ^(RECHARGING|SLOW_RECHARGE|ALMOST_FULL)$ ]]; then
        prefix=c
        class="$class charging"
    fi
    jq -nc --arg text "$prefix:$capacity%" --arg tooltip "Mouse ${status,,}" --arg class "$class" \
        '{$text, $tooltip, $class}'
    exit 0
fi
jq -nc '{text: "", tooltip: "", class: ""}'
