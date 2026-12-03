package product

import (
	"archive/zip"
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"os"
	"path/filepath"
	"strings"
)

const ManifestFile = "product.json"

type manifest struct {
	ID                string
	Title             string
	Subtitle          string
	Version           string
	Port              int
	DefaultInstallDir string
	HealthPath        string
	ValidateFiles     []string
	Script            string
	prefix            string
}

func inspect(data []byte, goos string) (manifest, error) {
	if len(data) == 0 || len(data) > MaxBytes {
		return manifest{}, errors.New("包的内容不正确")
	}
	reader, err := zip.NewReader(bytes.NewReader(data), int64(len(data)))
	if err != nil {
		return manifest{}, errors.New("包的内容不正确")
	}
	var total uint64
	names := map[string]string{}
	var manifestName string
	var manifestRaw []byte
	for _, file := range reader.File {
		name := file.Name
		if name == "" {
			continue
		}
		if _, err = safeZipPath(name); err != nil {
			return manifest{}, err
		}
		if file.Mode()&os.ModeSymlink != 0 {
			return manifest{}, errors.New("包的内容不正确")
		}
		total += file.UncompressedSize64
		if total > MaxBytes {
			return manifest{}, errors.New("包的内容不正确")
		}
		base := pathBase(name)
		if base != ManifestFile || strings.HasSuffix(name, "/") {
			continue
		}
		if manifestName != "" && strings.Count(name, "/") >= strings.Count(manifestName, "/") {
			continue
		}
		manifestName = name
		manifestRaw, err = readZip(file)
		if err != nil {
			return manifest{}, err
		}
	}
	if manifestName == "" {
		return manifest{}, errors.New("压缩包内未找到 " + ManifestFile)
	}
	prefix := ""
	if strings.Contains(manifestName, "/") {
		prefix = manifestName[:strings.LastIndex(manifestName, "/")+1]
	}
	for _, file := range reader.File {
		if !strings.HasPrefix(file.Name, prefix) || strings.HasSuffix(file.Name, "/") {
			continue
		}
		rel := strings.TrimPrefix(file.Name, prefix)
		if rel != "" {
			names[rel] = file.Name
		}
	}
	parsed, err := parseManifest(manifestRaw, goos, names)
	if err != nil {
		return manifest{}, err
	}
	parsed.prefix = prefix
	return parsed, nil
}

func extract(data []byte, prefix, dest string) error {
	reader, err := zip.NewReader(bytes.NewReader(data), int64(len(data)))
	if err != nil {
		return errors.New("包的内容不正确")
	}
	if err = os.MkdirAll(dest, 0o755); err != nil {
		return errors.New("写不进去")
	}
	root, err := filepath.Abs(dest)
	if err != nil {
		return errors.New("写不进去")
	}
	for _, file := range reader.File {
		if !strings.HasPrefix(file.Name, prefix) || strings.HasSuffix(file.Name, "/") {
			continue
		}
		rel := strings.TrimPrefix(file.Name, prefix)
		if rel == "" {
			continue
		}
		target := filepath.Join(root, filepath.FromSlash(rel))
		if !inside(root, target) {
			return errors.New("包的内容不正确")
		}
		if err = os.MkdirAll(filepath.Dir(target), 0o755); err != nil {
			return errors.New("写不进去")
		}
		body, err := readZip(file)
		if err != nil {
			return err
		}
		if err = os.WriteFile(target, body, 0o644); err != nil {
			return errors.New("写不进去")
		}
	}
	return nil
}

func readInstalled(dir, goos string) (manifest, error) {
	body, err := os.ReadFile(filepath.Join(dir, ManifestFile))
	if err != nil {
		return manifest{}, errors.New("校验文件缺失")
	}
	names := map[string]string{}
	info, err := os.ReadDir(dir)
	if err != nil {
		return manifest{}, errors.New("校验文件缺失")
	}
	for _, item := range info {
		if !item.IsDir() {
			names[item.Name()] = item.Name()
		}
	}
	return parseManifest(body, goos, names)
}

func parseManifest(raw []byte, goos string, names map[string]string) (manifest, error) {
	var data map[string]any
	if json.Unmarshal(raw, &data) != nil || data == nil {
		return manifest{}, errors.New("包的内容不正确")
	}
	version := 1
	if value, ok := data["manifestVersion"]; ok {
		number, ok := value.(float64)
		if !ok || number != 1 {
			return manifest{}, errors.New("不支持的 manifestVersion")
		}
		version = int(number)
	}
	_ = version
	id := strings.TrimSpace(text(data["id"]))
	title := strings.TrimSpace(text(data["title"]))
	var missing []string
	if id == "" {
		missing = append(missing, "id")
	}
	if title == "" {
		missing = append(missing, "title")
	}
	if len(missing) > 0 {
		return manifest{}, errors.New(ManifestFile + " 缺少字段: " + strings.Join(missing, ", "))
	}
	if strings.ContainsAny(id, `/\`) || strings.Contains(id, "..") {
		return manifest{}, errors.New("包的内容不正确")
	}
	files := stringList(data["validateFiles"])
	if len(files) == 0 {
		files = []string{"index.html"}
	}
	script := scriptName(data["platforms"], goos)
	if script == "" || names[script] == "" {
		return manifest{}, errors.New("没有这个系统的维护脚本")
	}
	if _, err := safeZipPath(script); err != nil {
		return manifest{}, err
	}
	health := strings.TrimSpace(text(data["healthPath"]))
	if health == "" {
		health = "/"
	}
	return manifest{
		ID: id, Title: title, Subtitle: text(data["subtitle"]), Version: text(data["version"]),
		Port: portOf(data["port"]), DefaultInstallDir: text(data["defaultInstallDir"]),
		HealthPath: health, ValidateFiles: files, Script: script,
	}, nil
}

func scriptName(value any, goos string) string {
	platforms, _ := value.(map[string]any)
	entry, _ := platforms[goos].(map[string]any)
	name := strings.TrimSpace(text(entry["serviceScript"]))
	if name == "" {
		if goos == "windows" {
			return "service.bat"
		}
		if goos == "linux" || goos == "darwin" {
			return "service.sh"
		}
		return ""
	}
	return name
}

func safeZipPath(name string) (string, error) {
	if name == "" || strings.Contains(name, "\\") || strings.HasPrefix(name, "/") || strings.Contains(name, ":") {
		return "", errors.New("包的内容不正确")
	}
	for _, part := range strings.Split(name, "/") {
		if part == ".." {
			return "", errors.New("包的内容不正确")
		}
	}
	return name, nil
}

func pathBase(name string) string {
	if slash := strings.LastIndex(name, "/"); slash >= 0 {
		return name[slash+1:]
	}
	return name
}

func readZip(file *zip.File) ([]byte, error) {
	if file.UncompressedSize64 > MaxBytes {
		return nil, errors.New("包的内容不正确")
	}
	reader, err := file.Open()
	if err != nil {
		return nil, errors.New("包的内容不正确")
	}
	defer reader.Close()
	body, err := io.ReadAll(io.LimitReader(reader, MaxBytes+1))
	if err != nil || len(body) > MaxBytes {
		return nil, errors.New("包的内容不正确")
	}
	return body, nil
}

func inside(root, target string) bool {
	rel, err := filepath.Rel(root, target)
	return err == nil && rel != ".." && !strings.HasPrefix(rel, ".."+string(filepath.Separator))
}

func text(value any) string {
	switch typed := value.(type) {
	case string:
		return typed
	default:
		return ""
	}
}

func portOf(value any) int {
	number, ok := value.(float64)
	if !ok || number < 0 || number > 65535 {
		return 0
	}
	return int(number)
}

func stringList(value any) []string {
	items, ok := value.([]any)
	if !ok || len(items) == 0 {
		return nil
	}
	var out []string
	for _, item := range items {
		name := strings.TrimSpace(text(item))
		if name != "" {
			out = append(out, name)
		}
	}
	return out
}
