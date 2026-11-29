package appver

import (
	"testing"
	"time"
)

func TestFormat(t *testing.T) {
	got := Format(time.Date(2026, 11, 29, 21, 46, 0, 0, time.Local))
	if got != "26.1129.2146" {
		t.Fatalf("nov %q", got)
	}
	got = Format(time.Date(2026, 1, 5, 9, 3, 0, 0, time.Local))
	if got != "26.105.0903" {
		t.Fatalf("jan %q", got)
	}
}

func TestCurrentUsesStamp(t *testing.T) {
	old := Stamp
	Stamp = "26.105.0903"
	defer func() { Stamp = old }()
	if Current() != "26.105.0903" {
		t.Fatalf("stamp %q", Current())
	}
}
