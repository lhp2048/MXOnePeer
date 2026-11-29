package portproxy

import (
	"net"
	"net/http"
	"strconv"
	"time"
)

type Host struct {
	servers []*http.Server
}

func ListenHost(handler http.Handler) (*Host, error) {
	host := &Host{}
	for _, network := range []string{"tcp4", "tcp6"} {
		addr := "0.0.0.0:" + strconv.Itoa(ProxyPort)
		if network == "tcp6" {
			addr = "[::]:" + strconv.Itoa(ProxyPort)
		}
		ln, err := net.Listen(network, addr)
		if err != nil {
			continue
		}
		server := &http.Server{Handler: handler, ReadHeaderTimeout: 5 * time.Second}
		host.servers = append(host.servers, server)
		go func() { _ = server.Serve(ln) }()
	}
	if len(host.servers) == 0 {
		return nil, ErrBadPort
	}
	return host, nil
}

func (h *Host) Close() {
	if h == nil {
		return
	}
	for _, server := range h.servers {
		_ = server.Close()
	}
}
