package product

import (
	"bytes"
	"context"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"
)

func TestApplyEmitsStagesAndScriptLog(t *testing.T) {
	state := t.TempDir()
	install := filepath.Join(t.TempDir(), "camera")
	var events []string
	store := &Store{Dir: state, GlobalDir: filepath.Join(state, "services"), GOOS: "linux", Run: func(context.Context, string, string, []string) (string, error) {
		return "hello\n", nil
	}}
	_, err := store.apply(context.Background(), packageZip(t, install, "1", "service.sh"), "camera.zip", "install", func(kind, text string) {
		events = append(events, kind+":"+text)
	})
	if err != nil {
		t.Fatal(err)
	}
	joined := strings.Join(events, "\n")
	for _, want := range []string{"stage:正在检查安装包", "stage:正在解压", "stage:正在安装", "log:hello"} {
		if !strings.Contains(joined, want) {
			t.Fatalf("missing %s in %s", want, joined)
		}
	}
}

func TestSecondMaintenanceIsRejectedWhileBusy(t *testing.T) {
	state := t.TempDir()
	install := filepath.Join(t.TempDir(), "camera")
	started := make(chan struct{})
	release := make(chan struct{})
	var once sync.Once
	store := &Store{Dir: state, GlobalDir: filepath.Join(state, "services"), GOOS: "linux", Run: func(context.Context, string, string, []string) (string, error) {
		once.Do(func() { close(started) })
		<-release
		return "", nil
	}}
	done := make(chan error, 1)
	payload := packageZip(t, install, "1", "service.sh")
	go func() {
		_, err := store.Apply(context.Background(), payload, "a.zip", "install")
		done <- err
	}()
	select {
	case <-started:
	case <-time.After(2 * time.Second):
		t.Fatal("install did not start")
	}
	_, err := store.Apply(context.Background(), packageZip(t, install, "2", "service.sh"), "b.zip", "install")
	if err == nil || err.Error() != "正在维护" {
		t.Fatalf("second: %v", err)
	}
	close(release)
	if err = <-done; err != nil {
		t.Fatal(err)
	}
}

func TestInstallHTTPStreamsLog(t *testing.T) {
	state := t.TempDir()
	install := filepath.Join(t.TempDir(), "camera")
	store := &Store{Dir: state, GlobalDir: filepath.Join(state, "services"), GOOS: "linux", Run: func(context.Context, string, string, []string) (string, error) {
		return "hello", nil
	}}
	req := httptest.NewRequest(http.MethodPost, "/services", bytes.NewReader(packageZip(t, install, "1", "service.sh")))
	req.Header.Set("X-Mx-Action", "install")
	req.Header.Set("X-Mx-Filename", "camera.zip")
	rec := httptest.NewRecorder()
	serveServices(rec, req, store)
	body := rec.Body.String()
	if rec.Code != http.StatusOK {
		t.Fatalf("status %d %s", rec.Code, body)
	}
	if !strings.Contains(body, `"log":"hello"`) || !strings.Contains(body, `"ok":true`) {
		t.Fatalf("body %s", body)
	}
}
