package portproxy

import (
	"context"
	"net"
	"net/http"
	"net/http/httputil"
	"strconv"
	"sync"
	"time"
)

type Dial func(ctx context.Context, network, addr string) (net.Conn, error)

type Local struct {
	mu    sync.Mutex
	sites map[string]string
	dial  func() Dial
}

func NewLocal(dial func() Dial) *Local {
	return &Local{sites: map[string]string{}, dial: dial}
}

func (l *Local) Open(ip string, port int) (string, error) {
	return l.OpenVia(ip, port, false)
}

func (l *Local) OpenVia(ip string, port int, direct bool) (string, error) {
	key := ip + "\x00" + strconv.Itoa(port)
	if direct {
		key += "\x00direct"
	}
	l.mu.Lock()
	defer l.mu.Unlock()
	if addr, ok := l.sites[key]; ok {
		return addr, nil
	}
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return "", err
	}
	server := &http.Server{
		Handler:           l.forward(ip, port, direct),
		ReadHeaderTimeout: 5 * time.Second,
	}
	go func() { _ = server.Serve(ln) }()
	addr := ln.Addr().String()
	l.sites[key] = addr
	return addr, nil
}

func (l *Local) forward(ip string, port int, direct bool) http.Handler {
	target := net.JoinHostPort(ip, strconv.Itoa(ProxyPort))
	open := l.opener(ip, direct)
	return &httputil.ReverseProxy{
		FlushInterval: -1,
		Director: func(req *http.Request) {
			req.Header.Del("Accept-Encoding")
			req.URL.Scheme = "http"
			req.URL.Host = target
			req.Header.Set(Header, strconv.Itoa(port))
		},
		ModifyResponse: func(resp *http.Response) error {
			return rewriteResponse(resp, open)
		},
		Transport: &http.Transport{
			Proxy: nil,
			DialContext: func(ctx context.Context, network, addr string) (net.Conn, error) {
				if direct {
					return (&net.Dialer{}).DialContext(ctx, "tcp", target)
				}
				dialer := l.dial()
				if dialer == nil {
					return nil, ErrBadPort
				}
				return dialer(ctx, "tcp", target)
			},
			ResponseHeaderTimeout: 30 * time.Second,
			IdleConnTimeout:       30 * time.Second,
		},
		ErrorHandler: func(w http.ResponseWriter, r *http.Request, err error) {
			http.Error(w, "打不开这个端口\n", http.StatusBadGateway)
		},
	}
}

func (l *Local) opener(ip string, direct bool) func(port int) (string, bool) {
	return func(port int) (string, bool) {
		if CheckPort(port) != nil {
			return "", false
		}
		addr, err := l.OpenVia(ip, port, direct)
		if err != nil || addr == "" {
			return "", false
		}
		return addr, true
	}
}
