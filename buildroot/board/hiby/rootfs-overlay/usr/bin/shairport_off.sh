#!/bin/sh
#
# Stops AirPlay: every shairport that shairport_on.sh started
# (src/system/remote/airplay.c).

killall shairport 2>/dev/null
exit 0
