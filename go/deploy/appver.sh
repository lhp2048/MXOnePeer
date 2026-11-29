#!/bin/sh
# Prints YY.MDD.hhmm and the -ldflags fragment that stamps appver.Stamp.
python3 -c 'from datetime import datetime; n=datetime.now(); print("%d.%d%02d.%02d%02d" % (n.year % 100, n.month, n.day, n.hour, n.minute))'
