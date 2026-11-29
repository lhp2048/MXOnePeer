package localaddr

import (
	"net"
	"net/netip"
	"sort"
)

func Valid(raw string) bool {
	ip, err := netip.ParseAddr(raw)
	if err != nil {
		return false
	}
	return ok(ip)
}

func List() []string {
	seen := map[string]struct{}{}
	var out []string
	ifaces, err := net.Interfaces()
	if err == nil {
		for _, iface := range ifaces {
			if iface.Flags&net.FlagUp == 0 || iface.Flags&net.FlagLoopback != 0 {
				continue
			}
			addrs, err := iface.Addrs()
			if err != nil {
				continue
			}
			for _, addr := range addrs {
				ip := ipFromAddr(addr)
				if !ok(ip) {
					continue
				}
				text := ip.String()
				if _, exists := seen[text]; exists {
					continue
				}
				seen[text] = struct{}{}
				out = append(out, text)
			}
		}
	}
	if len(out) == 0 {
		if ip := fallback(); ok(ip) {
			out = append(out, ip.String())
		}
	}
	sort.SliceStable(out, func(i, j int) bool {
		a := netip.MustParseAddr(out[i])
		b := netip.MustParseAddr(out[j])
		if a.Is4() != b.Is4() {
			return a.Is4()
		}
		return out[i] < out[j]
	})
	return out
}

func ok(ip netip.Addr) bool {
	if !ip.IsValid() || ip.IsLoopback() || ip.IsLinkLocalUnicast() || ip.IsMulticast() || ip.IsUnspecified() {
		return false
	}
	if isTailscale(ip) {
		return false
	}
	return ip.IsPrivate()
}

func isTailscale(ip netip.Addr) bool {
	if ip.Is4() {
		v4 := ip.As4()
		return v4[0] == 100 && v4[1] >= 64 && v4[1] <= 127
	}
	if !ip.Is6() {
		return false
	}
	v6 := ip.As16()
	return v6[0] == 0xfd && v6[1] == 0x7a && v6[2] == 0x11 && v6[3] == 0x5c && v6[4] == 0xa1 && v6[5] == 0xe0
}

func ipFromAddr(addr net.Addr) netip.Addr {
	switch v := addr.(type) {
	case *net.IPNet:
		parsed, err := netip.ParseAddr(v.IP.String())
		if err != nil {
			return netip.Addr{}
		}
		return parsed
	case *net.IPAddr:
		parsed, err := netip.ParseAddr(v.IP.String())
		if err != nil {
			return netip.Addr{}
		}
		return parsed
	default:
		host, _, err := net.SplitHostPort(addr.String())
		if err != nil {
			host = addr.String()
		}
		parsed, err := netip.ParseAddr(host)
		if err != nil {
			return netip.Addr{}
		}
		return parsed
	}
}

func fallback() netip.Addr {
	conn, err := net.Dial("udp", "8.8.8.8:53")
	if err != nil {
		return netip.Addr{}
	}
	defer conn.Close()
	addr, ok := conn.LocalAddr().(*net.UDPAddr)
	if !ok || addr == nil {
		return netip.Addr{}
	}
	parsed, err := netip.ParseAddr(addr.IP.String())
	if err != nil {
		return netip.Addr{}
	}
	return parsed
}
