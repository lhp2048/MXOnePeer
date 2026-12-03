package product

import (
	"archive/zip"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"testing"
)

func TestInstallWritesRecordAndRejectsSecondInstall(t *testing.T) {
	state := t.TempDir()
	install := filepath.Join(t.TempDir(), "camera")
	store := &Store{Dir: state, GlobalDir: filepath.Join(state, "services"), GOOS: "linux", Run: func(context.Context, string, string, []string) (string, error) {
		return "ok", nil
	}}
	record, err := store.Apply(context.Background(), packageZip(t, install, "1", "service.sh"), "camera.zip", "install")
	if err != nil {
		t.Fatal(err)
	}
	if record.ProductID != "camera" || record.Version != "1" || record.InstallDir != install {
		t.Fatalf("record %#v", record)
	}
	if _, err = os.Stat(filepath.Join(install, "product.json")); err != nil {
		t.Fatal(err)
	}
	_, err = store.Apply(context.Background(), packageZip(t, install, "2", "service.sh"), "camera.zip", "install")
	if err == nil || err.Error() != "已经安装" {
		t.Fatalf("second install: %v", err)
	}
}

func TestUpgradeRequiresRecordAndRestoresOnRestartFailure(t *testing.T) {
	state := t.TempDir()
	install := filepath.Join(t.TempDir(), "camera")
	var calls []string
	store := &Store{Dir: state, GlobalDir: filepath.Join(state, "services"), GOOS: "linux", Run: func(_ context.Context, dir, script string, args []string) (string, error) {
		calls = append(calls, args[0])
		if script != "service.sh" {
			t.Fatalf("script %s", script)
		}
		if err := os.WriteFile(filepath.Join(dir, "marker"), []byte(args[0]), 0o644); err != nil {
			t.Fatal(err)
		}
		if args[0] == "restart" {
			return "down", errors.New("exit")
		}
		return "ok", nil
	}}
	if _, err := store.Apply(context.Background(), packageZip(t, install, "1", "service.sh"), "a.zip", "upgrade"); err == nil || err.Error() != "还没有安装" {
		t.Fatalf("upgrade missing: %v", err)
	}
	if _, err := store.Apply(context.Background(), packageZip(t, install, "1", "service.sh"), "a.zip", "install"); err != nil {
		t.Fatal(err)
	}
	calls = nil
	_, err := store.Apply(context.Background(), packageZip(t, install, "2", "service.sh"), "b.zip", "upgrade")
	if err == nil || err.Error() != "down" {
		t.Fatalf("restart: %v", err)
	}
	if len(calls) != 2 || calls[0] != "install" || calls[1] != "restart" {
		t.Fatalf("calls %#v", calls)
	}
	body, err := os.ReadFile(filepath.Join(install, "product.json"))
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Contains(body, []byte(`"version": "1"`)) && !bytes.Contains(body, []byte(`"version":"1"`)) {
		t.Fatalf("restored manifest %s", body)
	}
	records := store.List()
	if len(records) != 1 || records[0].Version != "1" {
		t.Fatalf("records %#v", records)
	}
}

func TestUpgradeUpdatesRecord(t *testing.T) {
	state := t.TempDir()
	install := filepath.Join(t.TempDir(), "camera")
	store := &Store{Dir: state, GlobalDir: filepath.Join(state, "services"), GOOS: "darwin", Run: func(context.Context, string, string, []string) (string, error) {
		return "ok", nil
	}}
	if _, err := store.Apply(context.Background(), packageZip(t, install, "1", "service.sh"), "a.zip", "install"); err != nil {
		t.Fatal(err)
	}
	record, err := store.Apply(context.Background(), packageZip(t, install, "2", "service.sh"), "b.zip", "upgrade")
	if err != nil {
		t.Fatal(err)
	}
	if record.Version != "2" || record.LastZipName != "b.zip" {
		t.Fatalf("record %#v", record)
	}
}

func TestUpgradeLeavesRuntimeDataToTheScript(t *testing.T) {
	state := t.TempDir()
	install := filepath.Join(t.TempDir(), "camera")
	sawPrevious := false
	store := &Store{Dir: state, GlobalDir: filepath.Join(state, "services"), GOOS: "darwin", Run: func(_ context.Context, dir, _ string, args []string) (string, error) {
		if len(args) == 1 && args[0] == "install" {
			body, err := os.ReadFile(filepath.Join(dir+".previous", "data", "keep.db"))
			if err == nil && string(body) == "secret" {
				if _, statErr := os.Stat(filepath.Join(dir, "data", "keep.db")); os.IsNotExist(statErr) {
					sawPrevious = true
				}
			}
		}
		return "ok", nil
	}}
	if _, err := store.Apply(context.Background(), packageZip(t, install, "1", "service.sh"), "a.zip", "install"); err != nil {
		t.Fatal(err)
	}
	dataFile := filepath.Join(install, "data", "keep.db")
	if err := os.MkdirAll(filepath.Dir(dataFile), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(dataFile, []byte("secret"), 0o644); err != nil {
		t.Fatal(err)
	}
	if _, err := store.Apply(context.Background(), packageZip(t, install, "2", "service.sh"), "b.zip", "upgrade"); err != nil {
		t.Fatal(err)
	}
	if !sawPrevious {
		t.Fatal("install script did not see the previous data")
	}
	if _, err := os.Stat(dataFile); !os.IsNotExist(err) {
		t.Fatal("node copied runtime data")
	}
	if _, err := os.Stat(install + ".previous"); !os.IsNotExist(err) {
		t.Fatal("previous should be removed")
	}
}

func TestRejectsUnsafeZipAndMissingScript(t *testing.T) {
	state := t.TempDir()
	install := filepath.Join(t.TempDir(), "camera")
	store := &Store{Dir: state, GlobalDir: filepath.Join(state, "services"), GOOS: "linux", Run: func(context.Context, string, string, []string) (string, error) {
		t.Fatal("ran")
		return "", nil
	}}
	_, err := store.Apply(context.Background(), packageZip(t, install, "1", "service.sh", "../outside.txt"), "a.zip", "install")
	if err == nil || err.Error() != "包的内容不正确" {
		t.Fatalf("slip: %v", err)
	}
	_, err = store.Apply(context.Background(), packageZip(t, install, "1", ""), "a.zip", "install")
	if err == nil || err.Error() != "没有这个系统的维护脚本" {
		t.Fatalf("script: %v", err)
	}
	if _, err = os.Stat(install); !os.IsNotExist(err) {
		t.Fatal("install dir created")
	}
}

func TestActions(t *testing.T) {
	state := t.TempDir()
	install := filepath.Join(t.TempDir(), "camera")
	store := &Store{Dir: state, GlobalDir: filepath.Join(state, "services"), GOOS: "linux", Run: func(_ context.Context, _ string, _ string, args []string) (string, error) {
		if args[0] == "status" {
			return "running", nil
		}
		if args[0] == "install" || args[0] == "restart" || args[0] == "uninstall" {
			return "", nil
		}
		return "", errors.New("exit")
	}}
	if _, err := store.Action(context.Background(), "camera", "status"); err == nil || err.Error() != "还没有安装" {
		t.Fatalf("missing: %v", err)
	}
	if _, err := store.Apply(context.Background(), packageZip(t, install, "1", "service.sh"), "a.zip", "install"); err != nil {
		t.Fatal(err)
	}
	out, err := store.Action(context.Background(), "camera", "status")
	if err != nil || out != "running" {
		t.Fatalf("status %q %v", out, err)
	}
	if _, err = store.Action(context.Background(), "camera", "start"); err == nil || err.Error() != "exit" {
		t.Fatalf("start: %v", err)
	}
	if len(store.List()) != 1 {
		t.Fatal("record removed")
	}
	if _, err = store.Action(context.Background(), "camera", "uninstall"); err != nil {
		t.Fatal(err)
	}
	if len(store.List()) != 0 {
		t.Fatal("record kept")
	}
}

func TestExamplePackageAccepted(t *testing.T) {
	path := filepath.Join("..", "..", "..", "packaging", "mxonepeer-example-service.zip")
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	for _, system := range []string{"linux", "darwin", "windows"} {
		parsed, err := inspect(data, system)
		if err != nil {
			t.Fatalf("%s: %v", system, err)
		}
		if parsed.ID != "mxonepeer_example_service" || parsed.Version != "1.0.0" {
			t.Fatalf("%s manifest %#v", system, parsed)
		}
		want := "service.sh"
		if system == "windows" {
			want = "service.bat"
		}
		if parsed.Script != want {
			t.Fatalf("%s script %s", system, parsed.Script)
		}
	}
}

func TestListMergesGlobalAndNodeRecords(t *testing.T) {
	state := t.TempDir()
	global := filepath.Join(state, "services")
	if err := os.MkdirAll(global, 0o755); err != nil {
		t.Fatal(err)
	}
	install := filepath.Join(t.TempDir(), "manual")
	if err := os.MkdirAll(install, 0o755); err != nil {
		t.Fatal(err)
	}
	manifest := []byte(`{"manifestVersion":1,"id":"manual","title":"Manual","version":"2","platforms":{"linux":{"serviceScript":"service.sh"}}}`)
	if err := os.WriteFile(filepath.Join(install, "product.json"), manifest, 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(install, "service.sh"), []byte("echo ok\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	globalRecord := []byte(`{"productId":"manual","title":"Manual","version":"2","installDir":"` + install + `","port":9,"healthPath":"/health","serviceScript":"service.sh"}`)
	if err := os.WriteFile(filepath.Join(global, "manual.json"), globalRecord, 0o644); err != nil {
		t.Fatal(err)
	}
	store := &Store{Dir: state, GlobalDir: global, GOOS: "linux", Run: func(context.Context, string, string, []string) (string, error) {
		return "running", nil
	}}
	if _, err := store.Apply(context.Background(), packageZip(t, filepath.Join(t.TempDir(), "camera"), "1", "service.sh"), "camera.zip", "install"); err != nil {
		t.Fatal(err)
	}
	shared := []byte(`{"productId":"camera","title":"From file","version":"9","installDir":"/opt/camera","serviceScript":"service.sh"}`)
	if err := os.WriteFile(filepath.Join(global, "camera.json"), shared, 0o644); err != nil {
		t.Fatal(err)
	}
	records := store.List()
	if len(records) != 2 {
		t.Fatalf("merged %#v", records)
	}
	found := map[string]Record{}
	for _, record := range records {
		found[record.ProductID] = record
	}
	if found["camera"].Version != "9" || found["camera"].InstallDir != "/opt/camera" || found["camera"].LastZipName != "camera.zip" {
		t.Fatalf("camera %#v", found["camera"])
	}
	if found["manual"].Title != "Manual" || found["manual"].Port != 9 {
		t.Fatalf("manual %#v", found["manual"])
	}
	out, err := store.Action(context.Background(), "manual", "status")
	if err != nil || out != "running" {
		t.Fatalf("status %q %v", out, err)
	}
	if _, err = store.Apply(context.Background(), packageZip(t, install, "3", "service.sh"), "again.zip", "install"); err == nil || err.Error() != "已经安装" {
		t.Fatalf("install over global: %v", err)
	}
	if _, err = store.Action(context.Background(), "manual", "uninstall"); err != nil {
		t.Fatal(err)
	}
	if _, err = os.Stat(filepath.Join(global, "manual.json")); !os.IsNotExist(err) {
		t.Fatalf("global record remains: %v", err)
	}
}

func packageZip(t *testing.T, installDir, version, script string, extra ...string) []byte {
	t.Helper()
	manifest := map[string]any{
		"manifestVersion":   1,
		"id":                "camera",
		"title":             "Camera",
		"subtitle":          "门口",
		"version":           version,
		"port":              18099,
		"defaultInstallDir": installDir,
		"healthPath":        "/health",
		"validateFiles":     []string{"product.json", "service.sh"},
		"platforms": map[string]any{
			"linux":   map[string]any{"serviceScript": "service.sh"},
			"darwin":  map[string]any{"serviceScript": "service.sh"},
			"windows": map[string]any{"serviceScript": "service.bat"},
		},
	}
	raw, err := json.Marshal(manifest)
	if err != nil {
		t.Fatal(err)
	}
	var buf bytes.Buffer
	zw := zip.NewWriter(&buf)
	write := func(name, body string) {
		t.Helper()
		entry, err := zw.Create(name)
		if err != nil {
			t.Fatal(err)
		}
		if _, err = entry.Write([]byte(body)); err != nil {
			t.Fatal(err)
		}
	}
	write("product.json", string(raw))
	if script != "" {
		write(script, "echo ok")
	}
	for _, name := range extra {
		write(name, "x")
	}
	if err = zw.Close(); err != nil {
		t.Fatal(err)
	}
	return buf.Bytes()
}
