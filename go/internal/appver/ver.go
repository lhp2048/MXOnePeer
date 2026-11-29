package appver

import (
	"fmt"
	"time"
)

// Stamp is set at build time with -ldflags "-X .../appver.Stamp=YY.MDD.hhmm".
var Stamp string

func Format(t time.Time) string {
	t = t.Local()
	return fmt.Sprintf("%d.%d%02d.%02d%02d", t.Year()%100, int(t.Month()), t.Day(), t.Hour(), t.Minute())
}

func Current() string {
	if Stamp != "" {
		return Stamp
	}
	return Format(time.Now())
}
