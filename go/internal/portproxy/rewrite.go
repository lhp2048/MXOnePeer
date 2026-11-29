package portproxy

import (
	"bytes"
	"io"
	"net/http"
	"strconv"
	"strings"
)

const rewriteLimit = 2 << 20

type originKind int

const (
	kindHTTP originKind = iota
	kindEscaped
	kindProto
)

func rewriteResponse(resp *http.Response, open func(port int) (string, bool)) error {
	rewriteHeaders(resp, open)
	if resp.Body == nil || !rewriteType(resp.Header.Get("Content-Type")) {
		return nil
	}
	if resp.ContentLength > rewriteLimit {
		return nil
	}
	orig := resp.Body
	buf, err := io.ReadAll(io.LimitReader(orig, rewriteLimit+1))
	if err != nil {
		return err
	}
	if len(buf) > rewriteLimit {
		resp.Body = &bodyClose{Reader: io.MultiReader(bytes.NewReader(buf), orig), close: orig.Close}
		return nil
	}
	orig.Close()
	out := rewriteLoopback(buf, open)
	resp.Body = io.NopCloser(bytes.NewReader(out))
	resp.ContentLength = int64(len(out))
	resp.Header.Set("Content-Length", strconv.Itoa(len(out)))
	resp.Header.Del("Transfer-Encoding")
	return nil
}

func rewriteHeaders(resp *http.Response, open func(port int) (string, bool)) {
	for _, key := range []string{"Location", "Content-Location"} {
		vals := resp.Header.Values(key)
		if len(vals) == 0 {
			continue
		}
		resp.Header.Del(key)
		for _, value := range vals {
			resp.Header.Add(key, string(rewriteLoopback([]byte(value), open)))
		}
	}
}

func rewriteType(contentType string) bool {
	contentType = strings.ToLower(strings.TrimSpace(contentType))
	if i := strings.Index(contentType, ";"); i >= 0 {
		contentType = strings.TrimSpace(contentType[:i])
	}
	switch contentType {
	case "text/html", "text/css", "text/javascript", "text/plain", "text/xml",
		"application/javascript", "application/json", "application/xml",
		"application/xhtml+xml", "application/dash+xml",
		"application/vnd.apple.mpegurl", "application/x-mpegurl",
		"audio/mpegurl", "audio/x-mpegurl":
		return true
	default:
		return strings.HasPrefix(contentType, "text/")
	}
}

type bodyClose struct {
	io.Reader
	close func() error
}

func (b bodyClose) Close() error {
	if b.close == nil {
		return nil
	}
	return b.close()
}

func rewriteLoopback(body []byte, open func(port int) (string, bool)) []byte {
	s := string(body)
	var b strings.Builder
	b.Grow(len(s))
	for i := 0; i < len(s); {
		kind, next, port, ok := matchLoopback(s, i)
		if !ok {
			b.WriteByte(s[i])
			i++
			continue
		}
		addr, ok := open(port)
		if !ok || addr == "" {
			b.WriteString(s[i:next])
			i = next
			continue
		}
		switch kind {
		case kindEscaped:
			b.WriteString("http:\\/\\/")
		case kindProto:
			b.WriteString("//")
		default:
			b.WriteString("http://")
		}
		b.WriteString(addr)
		i = next
	}
	return []byte(b.String())
}

func matchLoopback(s string, i int) (kind originKind, next int, port int, ok bool) {
	kind, rest, https, ok := schemeAt(s, i)
	if !ok {
		return 0, 0, 0, false
	}
	hostEnd, ok := hostAt(s, rest)
	if !ok {
		return 0, 0, 0, false
	}
	def := 80
	if https {
		def = 443
	}
	port, next, ok = takePort(s, hostEnd, def)
	if !ok {
		return 0, 0, 0, false
	}
	return kind, next, port, true
}

func schemeAt(s string, i int) (kind originKind, rest int, https bool, ok bool) {
	part := s[i:]
	switch {
	case hasPrefixFold(part, "https:\\/\\/"):
		return kindEscaped, i + len("https:\\/\\/"), true, true
	case hasPrefixFold(part, "http:\\/\\/"):
		return kindEscaped, i + len("http:\\/\\/"), false, true
	case hasPrefixFold(part, "https://"):
		return kindHTTP, i + len("https://"), true, true
	case hasPrefixFold(part, "http://"):
		return kindHTTP, i + len("http://"), false, true
	case strings.HasPrefix(part, "//"):
		return kindProto, i + 2, false, true
	default:
		return 0, 0, false, false
	}
}

func hostAt(s string, i int) (int, bool) {
	for _, host := range []string{"127.0.0.1", "localhost", "[::1]"} {
		if len(s)-i < len(host) {
			continue
		}
		if strings.EqualFold(s[i:i+len(host)], host) {
			return i + len(host), true
		}
	}
	return 0, false
}

func takePort(s string, i int, defaultPort int) (int, int, bool) {
	if i >= len(s) || s[i] != ':' {
		if !boundary(s, i) {
			return 0, 0, false
		}
		return defaultPort, i, true
	}
	j := i + 1
	if j >= len(s) || s[j] < '0' || s[j] > '9' {
		return 0, 0, false
	}
	n := 0
	for j < len(s) && s[j] >= '0' && s[j] <= '9' {
		n = n*10 + int(s[j]-'0')
		if n > 65535 {
			return 0, 0, false
		}
		j++
	}
	if !boundary(s, j) {
		return 0, 0, false
	}
	return n, j, true
}

func boundary(s string, i int) bool {
	if i >= len(s) {
		return true
	}
	switch s[i] {
	case '/', '\\', '?', '#', '"', '\'', ' ', '\n', '\r', '\t', '<', '>', ')':
		return true
	default:
		return false
	}
}

func hasPrefixFold(s, prefix string) bool {
	return len(s) >= len(prefix) && strings.EqualFold(s[:len(prefix)], prefix)
}
