package product

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"time"
)

const MaxBytes = 512 * 1024 * 1024

type Record struct {
	ProductID     string   `json:"productId"`
	Title         string   `json:"title"`
	Subtitle      string   `json:"subtitle"`
	Version       string   `json:"version"`
	InstallDir    string   `json:"installDir"`
	Port          int      `json:"port,omitempty"`
	HealthPath    string   `json:"healthPath"`
	ValidateFiles []string `json:"validateFiles"`
	LastZipName   string   `json:"lastZipName"`
	InstalledAt   string   `json:"installedAt"`
	UpdatedAt     string   `json:"updatedAt"`
}

type Runner func(ctx context.Context, dir, script string, args []string) (string, error)

type Store struct {
	Dir       string
	GlobalDir string
	GOOS      string
	Run       Runner
	mu        sync.Mutex
	op        sync.Mutex
}

func (s *Store) List() []Record {
	s.mu.Lock()
	node := s.load()
	s.mu.Unlock()
	merged := mergeRecords(node, s.loadGlobal())
	sortRecords(merged)
	return nonNil(merged)
}

func (s *Store) Apply(ctx context.Context, data []byte, zipName, action string) (Record, error) {
	return s.apply(ctx, data, zipName, action, nil)
}

func (s *Store) apply(ctx context.Context, data []byte, zipName, action string, emit func(string, string)) (Record, error) {
	if action != "install" && action != "upgrade" {
		return Record{}, errors.New("动作不正确")
	}
	if !s.op.TryLock() {
		return Record{}, errors.New("正在维护")
	}
	defer s.op.Unlock()
	send(emit, "stage", "正在检查安装包")
	pkg, err := inspect(data, s.goos())
	if err != nil {
		return Record{}, err
	}
	s.mu.Lock()
	records := s.load()
	s.mu.Unlock()
	existing := findRecord(mergeRecords(records, s.loadGlobal()), pkg.ID)
	if action == "install" && existing != nil {
		return Record{}, errors.New("已经安装")
	}
	if action == "upgrade" && existing == nil {
		return Record{}, errors.New("还没有安装")
	}
	installDir, err := expandDir(pkg.DefaultInstallDir, pkg.ID)
	if err != nil {
		return Record{}, err
	}
	send(emit, "stage", "正在解压")
	staging := filepath.Join(s.Dir, "staging", pkg.ID)
	_ = os.RemoveAll(staging)
	if err = extract(data, pkg.prefix, staging); err != nil {
		_ = os.RemoveAll(staging)
		return Record{}, err
	}
	if err = missingFiles(staging, pkg.ValidateFiles); err != nil {
		_ = os.RemoveAll(staging)
		return Record{}, err
	}
	restore, err := swapIn(staging, installDir)
	if err != nil {
		_ = os.RemoveAll(staging)
		return Record{}, errors.New("写不进去")
	}
	send(emit, "stage", installStage(action))
	if _, err = s.run(ctx, installDir, pkg.Script, []string{"install"}, emit); err != nil {
		_ = restore()
		return Record{}, err
	}
	if action == "upgrade" {
		send(emit, "stage", "正在重启")
		if _, err = s.run(ctx, installDir, pkg.Script, []string{"restart"}, emit); err != nil {
			_ = restore()
			return Record{}, err
		}
	}
	now := time.Now().UTC().Format(time.RFC3339)
	installed := now
	if existing != nil && existing.InstalledAt != "" {
		installed = existing.InstalledAt
	}
	record := Record{
		ProductID: pkg.ID, Title: pkg.Title, Subtitle: pkg.Subtitle, Version: pkg.Version,
		InstallDir: installDir, Port: pkg.Port, HealthPath: pkg.HealthPath,
		ValidateFiles: append([]string{}, pkg.ValidateFiles...), LastZipName: zipName,
		InstalledAt: installed, UpdatedAt: now,
	}
	records = dropRecord(records, pkg.ID)
	records = append(records, record)
	s.mu.Lock()
	err = s.save(records)
	s.mu.Unlock()
	if err != nil {
		_ = restore()
		return Record{}, errors.New("写不进去")
	}
	_ = os.RemoveAll(installDir + ".previous")
	return record, nil
}

func installStage(action string) string {
	if action == "upgrade" {
		return "正在更新"
	}
	return "正在安装"
}

func send(emit func(string, string), kind, text string) {
	if emit != nil && text != "" {
		emit(kind, text)
	}
}

func (s *Store) Action(ctx context.Context, id, action string) (string, error) {
	return s.action(ctx, id, action, nil)
}

func (s *Store) action(ctx context.Context, id, action string, emit func(string, string)) (string, error) {
	switch action {
	case "start", "stop", "restart", "status", "uninstall":
	default:
		return "", errors.New("动作不正确")
	}
	if !s.op.TryLock() {
		return "", errors.New("正在维护")
	}
	defer s.op.Unlock()
	if action == "uninstall" {
		send(emit, "stage", "正在检查安装包")
	}
	s.mu.Lock()
	records := s.load()
	s.mu.Unlock()
	record := findRecord(mergeRecords(records, s.loadGlobal()), id)
	if record == nil {
		return "", errors.New("还没有安装")
	}
	pkg, err := readInstalled(record.InstallDir, s.goos())
	if err != nil {
		return "", err
	}
	if action == "uninstall" {
		send(emit, "stage", "正在卸载")
	}
	out, err := s.run(ctx, record.InstallDir, pkg.Script, []string{action}, emit)
	if err != nil {
		return "", err
	}
	if action == "uninstall" {
		s.mu.Lock()
		err = s.save(dropRecord(records, id))
		s.mu.Unlock()
		if err != nil {
			return "", errors.New("写不进去")
		}
		s.removeGlobal(id)
	}
	return out, nil
}

func (s *Store) goos() string {
	if s.GOOS != "" {
		return s.GOOS
	}
	return runtime.GOOS
}

func (s *Store) run(ctx context.Context, dir, script string, args []string, emit func(string, string)) (string, error) {
	var out string
	var err error
	if s.Run != nil {
		out, err = s.Run(ctx, dir, script, args)
		for _, line := range strings.Split(strings.TrimSuffix(out, "\n"), "\n") {
			send(emit, "log", strings.TrimSpace(line))
		}
	} else {
		out, err = runScript(ctx, dir, script, args, func(line string) {
			send(emit, "log", line)
		})
	}
	if err != nil {
		fallback := "执行失败"
		if len(args) > 0 && args[0] == "install" {
			fallback = "安装失败"
		}
		return "", errors.New(failText(out, err, fallback))
	}
	return out, nil
}

func failText(out string, err error, fallback string) string {
	text := strings.TrimSpace(out)
	if text == "" && err != nil {
		text = strings.TrimSpace(err.Error())
	}
	if text == "" {
		text = fallback
	}
	if len(text) > 500 {
		text = text[:500]
	}
	return text
}

func (s *Store) load() []Record {
	body, err := os.ReadFile(s.recordsPath())
	if err != nil {
		return nil
	}
	var store struct {
		Records []Record `json:"records"`
	}
	if json.Unmarshal(body, &store) != nil {
		return nil
	}
	return store.Records
}

func (s *Store) save(records []Record) error {
	if records == nil {
		records = []Record{}
	}
	sortRecords(records)
	body, err := json.MarshalIndent(struct {
		Records []Record `json:"records"`
	}{Records: records}, "", "  ")
	if err != nil {
		return err
	}
	path := s.recordsPath()
	if err = os.MkdirAll(filepath.Dir(path), 0o750); err != nil {
		return err
	}
	return os.WriteFile(path, append(body, '\n'), 0o600)
}

func (s *Store) recordsPath() string {
	return filepath.Join(s.Dir, "data", "install-records.json")
}

func (s *Store) globalDir() string {
	if s.GlobalDir != "" {
		return s.GlobalDir
	}
	home, err := os.UserHomeDir()
	if err != nil || home == "" {
		return ""
	}
	return filepath.Join(home, ".mxonepeer", "services")
}

func (s *Store) loadGlobal() []Record {
	dir := s.globalDir()
	if dir == "" {
		return nil
	}
	entries, err := os.ReadDir(dir)
	if err != nil {
		return nil
	}
	var records []Record
	for _, entry := range entries {
		name := entry.Name()
		if entry.IsDir() || !strings.HasSuffix(name, ".json") {
			continue
		}
		id := strings.TrimSuffix(name, ".json")
		if !validProductID(id) {
			continue
		}
		body, err := os.ReadFile(filepath.Join(dir, name))
		if err != nil {
			continue
		}
		var record Record
		if json.Unmarshal(body, &record) != nil || record.ProductID != id {
			continue
		}
		records = append(records, record)
	}
	return records
}

func (s *Store) removeGlobal(id string) {
	dir := s.globalDir()
	if dir == "" || !validProductID(id) {
		return
	}
	_ = os.Remove(filepath.Join(dir, id+".json"))
}

func mergeRecords(node, global []Record) []Record {
	merged := make([]Record, 0, len(node)+len(global))
	index := map[string]int{}
	for _, record := range node {
		if !validProductID(record.ProductID) {
			continue
		}
		index[record.ProductID] = len(merged)
		merged = append(merged, record)
	}
	for _, record := range global {
		if !validProductID(record.ProductID) {
			continue
		}
		at, ok := index[record.ProductID]
		if !ok {
			index[record.ProductID] = len(merged)
			merged = append(merged, record)
			continue
		}
		merged[at] = fillRecord(record, merged[at])
	}
	return merged
}

func fillRecord(primary, fallback Record) Record {
	if primary.Title == "" {
		primary.Title = fallback.Title
	}
	if primary.Subtitle == "" {
		primary.Subtitle = fallback.Subtitle
	}
	if primary.Version == "" {
		primary.Version = fallback.Version
	}
	if primary.InstallDir == "" {
		primary.InstallDir = fallback.InstallDir
	}
	if primary.Port == 0 {
		primary.Port = fallback.Port
	}
	if primary.HealthPath == "" {
		primary.HealthPath = fallback.HealthPath
	}
	if primary.LastZipName == "" {
		primary.LastZipName = fallback.LastZipName
	}
	if len(primary.ValidateFiles) == 0 {
		primary.ValidateFiles = fallback.ValidateFiles
	}
	if primary.InstalledAt == "" {
		primary.InstalledAt = fallback.InstalledAt
	}
	if primary.UpdatedAt == "" {
		primary.UpdatedAt = fallback.UpdatedAt
	}
	return primary
}

func validProductID(id string) bool {
	if id == "" {
		return false
	}
	for _, r := range id {
		if (r < 'a' || r > 'z') && (r < 'A' || r > 'Z') && (r < '0' || r > '9') && r != '_' && r != '-' {
			return false
		}
	}
	return true
}

func findRecord(records []Record, id string) *Record {
	for i := range records {
		if records[i].ProductID == id {
			return &records[i]
		}
	}
	return nil
}

func dropRecord(records []Record, id string) []Record {
	next := make([]Record, 0, len(records))
	for _, record := range records {
		if record.ProductID != id {
			next = append(next, record)
		}
	}
	return next
}

func sortRecords(records []Record) {
	for i := 1; i < len(records); i++ {
		item := records[i]
		j := i
		for j > 0 && recordName(records[j-1]) > recordName(item) {
			records[j] = records[j-1]
			j--
		}
		records[j] = item
	}
}

func recordName(record Record) string {
	if record.Title != "" {
		return record.Title
	}
	return record.ProductID
}

func nonNil(records []Record) []Record {
	if records == nil {
		return []Record{}
	}
	return records
}

func expandDir(dir, id string) (string, error) {
	dir = strings.TrimSpace(dir)
	if dir == "" || dir == "~" {
		home, err := os.UserHomeDir()
		if err != nil {
			return "", errors.New("写不进去")
		}
		if dir == "" {
			return filepath.Join(home, id), nil
		}
		return home, nil
	}
	if strings.HasPrefix(dir, "~/") || strings.HasPrefix(dir, "~\\") {
		home, err := os.UserHomeDir()
		if err != nil {
			return "", errors.New("写不进去")
		}
		dir = filepath.Join(home, dir[2:])
	}
	return dir, nil
}

func missingFiles(dir string, names []string) error {
	for _, name := range names {
		info, err := os.Stat(filepath.Join(dir, filepath.FromSlash(name)))
		if err != nil || info.IsDir() {
			return errors.New("校验文件缺失")
		}
	}
	return nil
}

func exists(path string) bool {
	info, err := os.Stat(path)
	return err == nil && info.IsDir()
}

func swapIn(staging, dest string) (func() error, error) {
	previous := dest + ".previous"
	_ = os.RemoveAll(previous)
	had := exists(dest)
	if had {
		if err := moveTree(dest, previous); err != nil {
			return nil, err
		}
	}
	if err := os.MkdirAll(filepath.Dir(dest), 0o755); err != nil {
		if had {
			_ = moveTree(previous, dest)
		}
		return nil, err
	}
	if err := moveTree(staging, dest); err != nil {
		if had {
			_ = moveTree(previous, dest)
		}
		return nil, err
	}
	return func() error {
		if err := os.RemoveAll(dest); err != nil {
			return err
		}
		if had {
			return moveTree(previous, dest)
		}
		return nil
	}, nil
}

func moveTree(src, dst string) error {
	if err := os.Rename(src, dst); err == nil {
		return nil
	}
	if err := copyTree(src, dst); err != nil {
		return err
	}
	return os.RemoveAll(src)
}

func copyTree(src, dst string) error {
	return filepath.Walk(src, func(path string, info os.FileInfo, err error) error {
		if err != nil {
			return err
		}
		rel, err := filepath.Rel(src, path)
		if err != nil {
			return err
		}
		target := filepath.Join(dst, rel)
		if info.IsDir() {
			return os.MkdirAll(target, 0o755)
		}
		if info.Mode()&os.ModeSymlink != 0 {
			return errors.New("包的内容不正确")
		}
		return copyFile(path, target, info.Mode())
	})
}

func copyFile(src, dst string, mode os.FileMode) error {
	input, err := os.Open(src)
	if err != nil {
		return err
	}
	defer input.Close()
	if err = os.MkdirAll(filepath.Dir(dst), 0o755); err != nil {
		return err
	}
	output, err := os.OpenFile(dst, os.O_CREATE|os.O_TRUNC|os.O_WRONLY, mode.Perm())
	if err != nil {
		return err
	}
	defer output.Close()
	_, err = io.Copy(output, input)
	return err
}
