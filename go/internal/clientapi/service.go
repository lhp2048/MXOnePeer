package clientapi

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"strings"
)

var ErrCannotMaintain = errors.New("这个节点不能维护")

func CheckService(ip, runtimeID string, nodes []Node) error {
	if !Allowed(ip, nodes) {
		return ErrNodeAddress
	}
	if IsSelf(ip, nodes) || (!strings.HasPrefix(runtimeID, "go/") && !strings.HasPrefix(runtimeID, "python/")) {
		return ErrCannotMaintain
	}
	return nil
}

func NodeURL(ip, path string) string {
	host := ip
	if strings.Contains(ip, ":") {
		host = "[" + ip + "]"
	}
	return "http://" + host + ":18020" + path
}

func Exchange(ctx context.Context, dial func(context.Context, string, string) (net.Conn, error), method, ip, path string, header map[string]string, payload []byte) (int, []byte, error) {
	req, err := http.NewRequestWithContext(ctx, method, NodeURL(ip, path), bytes.NewReader(payload))
	if err != nil {
		return http.StatusBadGateway, nil, ErrUpload
	}
	for key, value := range header {
		req.Header.Set(key, value)
	}
	if payload != nil {
		req.ContentLength = int64(len(payload))
	}
	client := &http.Client{
		Transport: &http.Transport{DialContext: dial},
		CheckRedirect: func(*http.Request, []*http.Request) error {
			return http.ErrUseLastResponse
		},
	}
	resp, err := client.Do(req)
	if err != nil {
		return http.StatusBadGateway, nil, ErrUpload
	}
	defer resp.Body.Close()
	body, _ := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	return resp.StatusCode, body, nil
}

func Proxy(ctx context.Context, w http.ResponseWriter, dial func(context.Context, string, string) (net.Conn, error), method, ip, path string, header map[string]string, payload []byte, fallback string) {
	req, err := http.NewRequestWithContext(ctx, method, NodeURL(ip, path), bytes.NewReader(payload))
	if err != nil {
		WriteStreamError(w, fallback)
		return
	}
	for key, value := range header {
		req.Header.Set(key, value)
	}
	if payload != nil {
		req.ContentLength = int64(len(payload))
	}
	client := &http.Client{
		Transport: &http.Transport{DialContext: dial},
		CheckRedirect: func(*http.Request, []*http.Request) error {
			return http.ErrUseLastResponse
		},
	}
	resp, err := client.Do(req)
	if err != nil {
		WriteStreamError(w, fallback)
		return
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		body, _ := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
		text := strings.TrimSpace(string(body))
		if text == "" {
			text = fallback
		}
		WriteStreamError(w, text)
		return
	}
	w.Header().Set("Content-Type", "application/x-ndjson")
	w.Header().Set("Cache-Control", "no-cache")
	w.WriteHeader(http.StatusOK)
	flusher, _ := w.(http.Flusher)
	buf := make([]byte, 1024)
	for {
		n, readErr := resp.Body.Read(buf)
		if n > 0 {
			_, _ = w.Write(buf[:n])
			if flusher != nil {
				flusher.Flush()
			}
		}
		if readErr != nil {
			return
		}
	}
}

func WriteStreamError(w http.ResponseWriter, text string) {
	w.Header().Set("Content-Type", "application/x-ndjson")
	w.WriteHeader(http.StatusOK)
	_ = json.NewEncoder(w).Encode(map[string]string{"error": text})
}
