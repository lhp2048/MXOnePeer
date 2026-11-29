package localaddr

import (
	"net/netip"
	"testing"
)

func TestOkKeepsPrivateAndDropsTailscale(t *testing.T) {
	keep := []string{"192.168.1.10", "10.0.0.8", "172.16.5.1", "fd12:3456:789a::1"}
	for _, raw := range keep {
		if !ok(netip.MustParseAddr(raw)) {
			t.Fatalf("want keep %s", raw)
		}
	}
	drop := []string{
		"127.0.0.1", "::1", "8.8.8.8", "100.64.0.1", "100.127.1.2",
		"fd7a:115c:a1e0::1", "169.254.1.1", "fe80::1",
	}
	for _, raw := range drop {
		if ok(netip.MustParseAddr(raw)) {
			t.Fatalf("want drop %s", raw)
		}
	}
}
