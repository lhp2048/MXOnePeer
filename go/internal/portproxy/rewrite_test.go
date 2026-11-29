package portproxy

import (
	"strconv"
	"strings"
	"testing"
)

func TestRewriteLoopbackMediaURLs(t *testing.T) {
	open := func(port int) (string, bool) {
		if CheckPort(port) != nil {
			return "", false
		}
		return "127.0.0.1:" + strconv.Itoa(50000+port), true
	}
	in := `<video src="http://127.0.0.1:8080/a.mp4"></video>` +
		`<script>u="http:\/\/localhost:8554\/b.m3u8"</script>` +
		`http://example.com:8080/keep http://127.0.0.1:8080x/no http://127.0.0.1:8082/yes //127.0.0.1/root`
	got := string(rewriteLoopback([]byte(in), open))
	for _, want := range []string{
		`src="http://127.0.0.1:58080/a.mp4"`,
		`u="http:\/\/127.0.0.1:58554\/b.m3u8"`,
		`http://example.com:8080/keep`,
		`http://127.0.0.1:8080x/no`,
		`http://127.0.0.1:58082/yes`,
		`//127.0.0.1:50080/root`,
	} {
		if !strings.Contains(got, want) {
			t.Fatalf("missing %q in %s", want, got)
		}
	}
	if strings.Contains(got, "localhost:8554") || strings.Contains(got, "127.0.0.1:8080/") {
		t.Fatalf("loopback origin left in %s", got)
	}
}
