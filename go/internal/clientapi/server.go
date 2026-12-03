package clientapi

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strings"

	"github.com/lhp2048/MXOnePeer/go/internal/appver"
	"github.com/lhp2048/MXOnePeer/go/internal/product"
	"github.com/lhp2048/MXOnePeer/go/internal/statusdoc"
	"github.com/lhp2048/MXOnePeer/go/internal/upgrade"
)

var ErrAuthKey = errors.New("auth key 必须以 tskey-auth- 开头。")
var ErrNodeAddress = errors.New("地址不在节点列表里")

type Session struct {
	BackendState      string   `json:"backendState"`
	Online            bool     `json:"online"`
	Hostname          string   `json:"hostname"`
	RequestedHostname string   `json:"requestedHostname"`
	TailscaleIPs      []string `json:"tailscaleIPs"`
	LoginURL          string   `json:"loginUrl"`
	AuthKeyConfigured bool     `json:"authKeyConfigured"`
	AuthKeyMasked     string   `json:"authKeyMasked"`
	LoginError        string   `json:"loginError"`
}

type Snapshot struct {
	Session    Session
	Nodes      []Node
	SelfStatus statusdoc.Document
}

var ErrBrowseOffline = errors.New("引擎没有启动")

type Browser interface {
	OpenBrowse(ip string, port int, path string, via string) (string, error)
}

type Source interface {
	Snapshot() Snapshot
	SaveAuthKey(key string) error
	StartLogin()
	Logout() error
	FetchStatus(ip string) (int, []byte)
}

func Handler(source Source) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/health":
			if r.Method != http.MethodGet {
				methodNotAllowed(w, http.MethodGet)
				return
			}
			writeJSON(w, http.StatusOK, map[string]any{"ok": true, "name": "mxonepeer-client", "version": appver.Current()})
		case "/session":
			if r.Method != http.MethodGet {
				methodNotAllowed(w, http.MethodGet)
				return
			}
			snap := source.Snapshot()
			snap.Session.TailscaleIPs = NonNil(snap.Session.TailscaleIPs)
			writeJSON(w, http.StatusOK, snap.Session)
		case "/authkey":
			if r.Method != http.MethodPost {
				methodNotAllowed(w, http.MethodPost)
				return
			}
			body, _ := io.ReadAll(io.LimitReader(r.Body, 1<<16))
			var req struct {
				AuthKey string `json:"authKey"`
			}
			_ = json.Unmarshal(body, &req)
			if err := source.SaveAuthKey(req.AuthKey); err != nil {
				http.Error(w, "auth key 必须以 tskey-auth- 开头。\n", http.StatusBadRequest)
				return
			}
			w.WriteHeader(http.StatusNoContent)
		case "/login":
			if r.Method != http.MethodPost {
				methodNotAllowed(w, http.MethodPost)
				return
			}
			source.StartLogin()
			w.WriteHeader(http.StatusNoContent)
		case "/logout":
			if r.Method != http.MethodPost {
				methodNotAllowed(w, http.MethodPost)
				return
			}
			if err := source.Logout(); err != nil {
				http.Error(w, "登出失败\n", http.StatusInternalServerError)
				return
			}
			w.WriteHeader(http.StatusNoContent)
		case "/nodes":
			if r.Method != http.MethodGet {
				methodNotAllowed(w, http.MethodGet)
				return
			}
			snap := source.Snapshot()
			nodes := snap.Nodes
			if nodes == nil {
				nodes = []Node{}
			}
			writeJSON(w, http.StatusOK, map[string]any{"nodes": nodes})
		case "/node-status":
			if r.Method != http.MethodGet {
				methodNotAllowed(w, http.MethodGet)
				return
			}
			serveNodeStatus(w, r, source)
		case "/upgrade":
			if r.Method != http.MethodPost {
				methodNotAllowed(w, http.MethodPost)
				return
			}
			serveUpgrade(w, r, source)
		case "/services":
			serveServices(w, r, source)
		case "/service-action":
			if r.Method != http.MethodPost {
				methodNotAllowed(w, http.MethodPost)
				return
			}
			serveServiceAction(w, r, source)
		case "/browse":
			if r.Method != http.MethodPost {
				methodNotAllowed(w, http.MethodPost)
				return
			}
			serveBrowse(w, r, source)
		default:
			http.NotFound(w, r)
		}
	})
}

func serveNodeStatus(w http.ResponseWriter, r *http.Request, source Source) {
	ip := r.URL.Query().Get("ip")
	snap := source.Snapshot()
	if !Allowed(ip, snap.Nodes) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "地址不在节点列表里"})
		return
	}
	if IsSelf(ip, snap.Nodes) {
		writeJSON(w, http.StatusOK, snap.SelfStatus)
		return
	}
	code, body := source.FetchStatus(ip)
	if code != http.StatusOK || !jsonObject(body) {
		writeJSON(w, http.StatusBadGateway, map[string]string{"error": "读不到状态"})
		return
	}
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write(body)
}

type Uploader interface {
	Upload(ip, runtimeID, filename string, payload []byte) (int, []byte)
}

type ServiceHost interface {
	ListServices(ip, runtimeID string) (int, []byte)
	ApplyService(ip, runtimeID, action, filename string, payload []byte) (int, []byte)
	ServiceAction(ip, runtimeID, id, action string) (int, []byte)
}

func serveUpgrade(w http.ResponseWriter, r *http.Request, source Source) {
	uploader, ok := source.(Uploader)
	if !ok {
		http.NotFound(w, r)
		return
	}
	r.Body = http.MaxBytesReader(w, r.Body, upgrade.MaxBytes)
	if err := r.ParseMultipartForm(upgrade.MaxBytes); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "文件名不正确"})
		return
	}
	file, header, err := r.FormFile("package")
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "文件名不正确"})
		return
	}
	defer file.Close()
	payload, err := io.ReadAll(file)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "包的内容不正确"})
		return
	}
	filename := strings.ReplaceAll(header.Filename, "\\", "/")
	if slash := strings.LastIndex(filename, "/"); slash >= 0 {
		filename = filename[slash+1:]
	}
	if err = CheckUpgrade(r.FormValue("ip"), r.FormValue("runtime"), filename, source.Snapshot().Nodes); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": err.Error()})
		return
	}
	code, body := uploader.Upload(r.FormValue("ip"), r.FormValue("runtime"), filename, payload)
	if code == http.StatusNoContent {
		w.WriteHeader(http.StatusNoContent)
		return
	}
	if code == http.StatusBadRequest || code == http.StatusInternalServerError {
		if jsonObject(body) {
			w.Header().Set("Content-Type", "application/json")
			w.WriteHeader(code)
			_, _ = w.Write(body)
			return
		}
		writeJSON(w, code, map[string]string{"error": strings.TrimSpace(string(body))})
		return
	}
	writeJSON(w, http.StatusBadGateway, map[string]string{"error": "传不上去"})
}

func serveServices(w http.ResponseWriter, r *http.Request, source Source) {
	host, ok := source.(ServiceHost)
	if !ok {
		http.NotFound(w, r)
		return
	}
	switch r.Method {
	case http.MethodGet:
		code, body := host.ListServices(r.URL.Query().Get("ip"), r.URL.Query().Get("runtime"))
		writeThrough(w, code, body, "读不到服务")
	case http.MethodPost:
		r.Body = http.MaxBytesReader(w, r.Body, product.MaxBytes)
		if err := r.ParseMultipartForm(product.MaxBytes); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "包的内容不正确"})
			return
		}
		file, header, err := r.FormFile("package")
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "包的内容不正确"})
			return
		}
		defer file.Close()
		payload, err := io.ReadAll(file)
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "包的内容不正确"})
			return
		}
		filename := strings.ReplaceAll(header.Filename, "\\", "/")
		if slash := strings.LastIndex(filename, "/"); slash >= 0 {
			filename = filename[slash+1:]
		}
		if stream, ok := source.(ServiceStreamer); ok {
			stream.StreamApply(w, r, r.FormValue("ip"), r.FormValue("runtime"), r.FormValue("action"), filename, payload)
			return
		}
		code, body := host.ApplyService(r.FormValue("ip"), r.FormValue("runtime"), r.FormValue("action"), filename, payload)
		writeThrough(w, code, body, "装不上")
	default:
		methodNotAllowed(w, "GET, POST")
	}
}

func serveServiceAction(w http.ResponseWriter, r *http.Request, source Source) {
	host, ok := source.(ServiceHost)
	if !ok {
		http.NotFound(w, r)
		return
	}
	body, _ := io.ReadAll(io.LimitReader(r.Body, 1<<16))
	var req struct {
		IP      string `json:"ip"`
		Runtime string `json:"runtime"`
		ID      string `json:"id"`
		Action  string `json:"action"`
	}
	if json.Unmarshal(body, &req) != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "动作不正确"})
		return
	}
	if req.Action == "uninstall" {
		if stream, ok := source.(ServiceStreamer); ok {
			stream.StreamUninstall(w, r, req.IP, req.Runtime, req.ID)
			return
		}
	}
	code, reply := host.ServiceAction(req.IP, req.Runtime, req.ID, req.Action)
	writeThrough(w, code, reply, "执行失败")
}

type ServiceStreamer interface {
	StreamApply(w http.ResponseWriter, r *http.Request, ip, runtimeID, action, filename string, payload []byte)
	StreamUninstall(w http.ResponseWriter, r *http.Request, ip, runtimeID, id string)
}

func writeThrough(w http.ResponseWriter, code int, body []byte, fallback string) {
	if code == http.StatusOK {
		if jsonObject(body) {
			w.Header().Set("Content-Type", "application/json")
			w.WriteHeader(http.StatusOK)
			_, _ = w.Write(body)
			return
		}
	}
	if code == http.StatusBadRequest || code == http.StatusInternalServerError {
		if jsonObject(body) {
			w.Header().Set("Content-Type", "application/json")
			w.WriteHeader(code)
			_, _ = w.Write(body)
			return
		}
		text := strings.TrimSpace(string(body))
		if text == "" {
			text = fallback
		}
		writeJSON(w, code, map[string]string{"error": text})
		return
	}
	writeJSON(w, http.StatusBadGateway, map[string]string{"error": fallback})
}

func serveBrowse(w http.ResponseWriter, r *http.Request, source Source) {
	browser, ok := source.(Browser)
	if !ok {
		http.NotFound(w, r)
		return
	}
	body, _ := io.ReadAll(io.LimitReader(r.Body, 1<<16))
	var req struct {
		IP   string `json:"ip"`
		Port int    `json:"port"`
		Path string `json:"path"`
		Via  string `json:"via"`
	}
	if json.Unmarshal(body, &req) != nil {
		http.Error(w, "端口不正确\n", http.StatusBadRequest)
		return
	}
	page, err := browser.OpenBrowse(req.IP, req.Port, req.Path, strings.TrimSpace(req.Via))
	if err != nil {
		status := http.StatusBadRequest
		if errors.Is(err, ErrBrowseOffline) {
			status = http.StatusBadGateway
		}
		http.Error(w, err.Error()+"\n", status)
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{"url": page})
}

func Allowed(ip string, nodes []Node) bool {
	return ip != "" && !strings.Contains(ip, " ") && containsIP(ip, nodes)
}

func IsSelf(ip string, nodes []Node) bool {
	for _, node := range nodes {
		if node.Self && containsOne(ip, node.TailscaleIPs) {
			return true
		}
	}
	return false
}

func containsIP(ip string, nodes []Node) bool {
	for _, node := range nodes {
		if containsOne(ip, node.TailscaleIPs) {
			return true
		}
	}
	return false
}

func containsOne(ip string, values []string) bool {
	for _, value := range values {
		if value == ip {
			return true
		}
	}
	return false
}

func jsonObject(body []byte) bool {
	var value map[string]any
	return json.Unmarshal(body, &value) == nil
}

func writeJSON(w http.ResponseWriter, status int, value any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(value)
}

func methodNotAllowed(w http.ResponseWriter, allow string) {
	w.Header().Set("Allow", allow)
	http.Error(w, "method not allowed\n", http.StatusMethodNotAllowed)
}
