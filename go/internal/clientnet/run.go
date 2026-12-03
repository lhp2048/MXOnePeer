package clientnet

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/lhp2048/MXOnePeer/go/internal/appver"
	"github.com/lhp2048/MXOnePeer/go/internal/clientapi"
	"github.com/lhp2048/MXOnePeer/go/internal/localaddr"
	"github.com/lhp2048/MXOnePeer/go/internal/portproxy"
	"github.com/lhp2048/MXOnePeer/go/internal/statusdoc"
	"github.com/lhp2048/MXOnePeer/go/internal/store"
	"github.com/lhp2048/MXOnePeer/go/internal/upgrade"
	"tailscale.com/client/local"
	"tailscale.com/tsnet"
)

var errRestart = errors.New("restart")

type Options struct {
	StateDir string
	Hostname string
	APIHost  string
	APIPort  int
	Port     int
}

type dialFunc func(ctx context.Context, network, addr string) (net.Conn, error)

type Live struct {
	dir       string
	sites     *portproxy.Local
	mu        sync.Mutex
	snap      clientapi.Snapshot
	login     bool
	loggedOut bool
	restart   chan struct{}
	dial      dialFunc
	client    *local.Client
}

func Run(ctx context.Context, opts Options) error {
	if opts.StateDir == "" {
		return errors.New("state dir is required")
	}
	live := &Live{dir: opts.StateDir, restart: make(chan struct{}, 1)}
	live.sites = portproxy.NewLocal(live.currentDial)
	listener, err := net.Listen("tcp", net.JoinHostPort(opts.APIHost, strconv.Itoa(opts.APIPort)))
	if err != nil {
		return err
	}
	api := &http.Server{Handler: clientapi.Handler(live), ReadHeaderTimeout: 5 * time.Second}
	go func() { _ = api.Serve(listener) }()
	defer func() {
		stop, cancel := context.WithTimeout(context.Background(), 2*time.Second)
		defer cancel()
		_ = api.Shutdown(stop)
	}()
	for {
		if ctx.Err() != nil {
			return nil
		}
		err = live.once(ctx, opts)
		if errors.Is(err, errRestart) {
			continue
		}
		if err != nil {
			live.setError(clientapi.Redact(err.Error()))
			log.Print(clientapi.Redact(err.Error()))
			select {
			case <-ctx.Done():
				return nil
			case <-time.After(3 * time.Second):
			}
		}
	}
}

func (l *Live) once(ctx context.Context, opts Options) error {
	l.mu.Lock()
	loggedOut := l.loggedOut
	l.mu.Unlock()
	if loggedOut {
		_ = os.Remove(filepath.Join(opts.StateDir, "tailscaled.state"))
		l.mu.Lock()
		l.snap = clientapi.Snapshot{}
		l.dial = nil
		l.mu.Unlock()
		select {
		case <-ctx.Done():
			return nil
		case <-l.restart:
			return errRestart
		}
	}
	name := store.ReadHostname(opts.StateDir)
	if name == "" {
		name = "mxonepeer-mac"
	}
	key := store.ReadAuthKey(opts.StateDir)
	l.mu.Lock()
	if l.login {
		key = ""
	}
	l.mu.Unlock()
	server := &tsnet.Server{
		Dir: opts.StateDir, Hostname: name, AuthKey: key, Ephemeral: false,
		Logf: func(format string, args ...any) {
			log.Print(clientapi.Redact(fmt.Sprintf(format, args...)))
		},
	}
	defer server.Close()
	if err := server.Start(); err != nil {
		return err
	}
	client, err := server.LocalClient()
	if err != nil {
		return err
	}
	l.mu.Lock()
	l.client = client
	l.mu.Unlock()
	defer func() {
		l.mu.Lock()
		l.client = nil
		l.mu.Unlock()
	}()
	statusLn, err := server.Listen("tcp", fmt.Sprintf(":%d", opts.Port))
	if err != nil {
		return err
	}
	statusSrv := &http.Server{Handler: tailStatus(client), ReadHeaderTimeout: 5 * time.Second}
	go func() { _ = statusSrv.Serve(statusLn) }()
	defer statusSrv.Close()
	proxyLn, err := server.Listen("tcp", fmt.Sprintf(":%d", portproxy.ProxyPort))
	if err != nil {
		return err
	}
	proxySrv := &http.Server{Handler: portproxy.Handler(), ReadHeaderTimeout: 5 * time.Second}
	go func() { _ = proxySrv.Serve(proxyLn) }()
	defer proxySrv.Close()
	lanProxy, _ := portproxy.ListenHost(portproxy.Handler())
	defer lanProxy.Close()
	l.setDial(server.Dial)
	defer l.setDial(nil)
	ticker := time.NewTicker(2 * time.Second)
	defer ticker.Stop()
	for {
		l.publish(ctx, client, name)
		select {
		case <-ctx.Done():
			return nil
		case <-l.restart:
			return errRestart
		case <-ticker.C:
		}
	}
}

func (l *Live) Snapshot() clientapi.Snapshot {
	l.mu.Lock()
	defer l.mu.Unlock()
	snap := l.snap
	snap.Session.TailscaleIPs = clientapi.NonNil(snap.Session.TailscaleIPs)
	if snap.Nodes == nil {
		snap.Nodes = []clientapi.Node{}
	}
	return snap
}

func (l *Live) SaveAuthKey(key string) error {
	if err := store.WriteAuthKey(l.dir, key); err != nil {
		return clientapi.ErrAuthKey
	}
	l.mu.Lock()
	l.login = false
	l.loggedOut = false
	l.mu.Unlock()
	l.poke()
	return nil
}

func (l *Live) StartLogin() {
	l.mu.Lock()
	l.login = true
	l.loggedOut = false
	l.mu.Unlock()
	l.poke()
}

func (l *Live) Logout() error {
	if err := store.ClearAuthKey(l.dir); err != nil {
		return err
	}
	l.mu.Lock()
	client := l.client
	l.loggedOut = true
	l.login = false
	l.snap = clientapi.Snapshot{}
	l.dial = nil
	l.mu.Unlock()
	if client != nil {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = client.Logout(ctx)
	}
	l.poke()
	return nil
}

func (l *Live) poke() {
	select {
	case l.restart <- struct{}{}:
	default:
	}
}

func (l *Live) currentDial() portproxy.Dial {
	l.mu.Lock()
	d := l.dial
	l.mu.Unlock()
	if d == nil {
		return nil
	}
	return func(ctx context.Context, network, addr string) (net.Conn, error) {
		return d(ctx, network, addr)
	}
}

func (l *Live) OpenBrowse(ip string, port int, path string, via string) (string, error) {
	if !clientapi.Allowed(ip, l.Snapshot().Nodes) {
		return "", clientapi.ErrNodeAddress
	}
	if err := portproxy.CheckPort(port); err != nil {
		return "", err
	}
	direct := via != ""
	if direct && !localaddr.Valid(via) {
		return "", clientapi.ErrNodeAddress
	}
	if !direct && l.currentDial() == nil {
		return "", clientapi.ErrBrowseOffline
	}
	target := ip
	if direct {
		target = via
	}
	addr, err := l.sites.OpenVia(target, port, direct)
	if err != nil {
		return "", clientapi.ErrBrowseOffline
	}
	return portproxy.PageURL(addr, path)
}

func (l *Live) setDial(dial dialFunc) {
	l.mu.Lock()
	l.dial = dial
	l.mu.Unlock()
}

func (l *Live) setError(text string) {
	l.mu.Lock()
	l.snap.Session.LoginError = text
	l.snap.Session.Online = false
	l.mu.Unlock()
}

func (l *Live) FetchStatus(ip string) (int, []byte) {
	l.mu.Lock()
	dial := l.dial
	l.mu.Unlock()
	if dial == nil {
		return http.StatusBadGateway, nil
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	httpClient := &http.Client{Timeout: 5 * time.Second, Transport: &http.Transport{DialContext: dial}}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, clientapi.StatusURL(ip), nil)
	if err != nil {
		return http.StatusBadGateway, nil
	}
	resp, err := httpClient.Do(req)
	if err != nil {
		return http.StatusBadGateway, nil
	}
	defer resp.Body.Close()
	body, _ := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	if parsed, ok := clientapi.ReadStatus(resp.StatusCode, body); ok {
		return http.StatusOK, parsed
	}
	return http.StatusBadGateway, nil
}

func (l *Live) Upload(ip, runtimeID, filename string, payload []byte) (int, []byte) {
	l.mu.Lock()
	nodes := append([]clientapi.Node(nil), l.snap.Nodes...)
	dial := l.dial
	l.mu.Unlock()
	if err := clientapi.CheckUpgrade(ip, runtimeID, filename, nodes); err != nil {
		buf := &bytes.Buffer{}
		_ = json.NewEncoder(buf).Encode(map[string]string{"error": err.Error()})
		return http.StatusBadRequest, buf.Bytes()
	}
	if dial == nil {
		return http.StatusBadGateway, []byte("{\"error\":\"传不上去\"}\n")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 180*time.Second)
	defer cancel()
	code, body, err := clientapi.PostUpgrade(ctx, dial, ip, runtimeID, filename, payload)
	if err != nil {
		text := strings.TrimSpace(string(body))
		if text == "" {
			text = "传不上去"
		}
		buf := &bytes.Buffer{}
		_ = json.NewEncoder(buf).Encode(map[string]string{"error": text})
		return http.StatusBadGateway, buf.Bytes()
	}
	if code == http.StatusNoContent {
		return http.StatusNoContent, nil
	}
	text := strings.TrimSpace(string(body))
	buf := &bytes.Buffer{}
	_ = json.NewEncoder(buf).Encode(map[string]string{"error": text})
	return code, buf.Bytes()
}

func (l *Live) ListServices(ip, runtimeID string) (int, []byte) {
	dial, code, body := l.gateService(ip, runtimeID, "读不到服务")
	if dial == nil {
		return code, body
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	status, reply, err := clientapi.Exchange(ctx, dial, http.MethodGet, ip, "/services", nil, nil)
	return serviceReply(status, reply, err, "读不到服务")
}

func (l *Live) StreamApply(w http.ResponseWriter, r *http.Request, ip, runtimeID, action, filename string, payload []byte) {
	l.streamService(w, r, ip, runtimeID, "装不上", http.MethodPost, "/services", map[string]string{
		"Content-Type":  "application/octet-stream",
		"X-Mx-Action":   action,
		"X-Mx-Filename": filename,
	}, payload, 10*time.Minute)
}

func (l *Live) StreamUninstall(w http.ResponseWriter, r *http.Request, ip, runtimeID, id string) {
	raw, _ := json.Marshal(map[string]string{"id": id, "action": "uninstall"})
	l.streamService(w, r, ip, runtimeID, "执行失败", http.MethodPost, "/services/action", map[string]string{
		"Content-Type": "application/json",
	}, raw, 10*time.Minute)
}

func (l *Live) streamService(w http.ResponseWriter, r *http.Request, ip, runtimeID, fallback, method, path string, header map[string]string, payload []byte, limit time.Duration) {
	dial, _, body := l.gateService(ip, runtimeID, fallback)
	if dial == nil {
		text := fallback
		var parsed map[string]string
		if json.Unmarshal(body, &parsed) == nil && parsed["error"] != "" {
			text = parsed["error"]
		}
		clientapi.WriteStreamError(w, text)
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), limit)
	defer cancel()
	clientapi.Proxy(ctx, w, dial, method, ip, path, header, payload, fallback)
}

func (l *Live) ApplyService(ip, runtimeID, action, filename string, payload []byte) (int, []byte) {
	dial, code, body := l.gateService(ip, runtimeID, "装不上")
	if dial == nil {
		return code, body
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Minute)
	defer cancel()
	status, reply, err := clientapi.Exchange(ctx, dial, http.MethodPost, ip, "/services", map[string]string{
		"Content-Type":  "application/octet-stream",
		"X-Mx-Action":   action,
		"X-Mx-Filename": filename,
	}, payload)
	return serviceReply(status, reply, err, "装不上")
}

func (l *Live) ServiceAction(ip, runtimeID, id, action string) (int, []byte) {
	dial, code, body := l.gateService(ip, runtimeID, "执行失败")
	if dial == nil {
		return code, body
	}
	raw, _ := json.Marshal(map[string]string{"id": id, "action": action})
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	status, reply, err := clientapi.Exchange(ctx, dial, http.MethodPost, ip, "/services/action", map[string]string{
		"Content-Type": "application/json",
	}, raw)
	return serviceReply(status, reply, err, "执行失败")
}

func (l *Live) gateService(ip, runtimeID, fallback string) (dialFunc, int, []byte) {
	l.mu.Lock()
	nodes := append([]clientapi.Node(nil), l.snap.Nodes...)
	dial := l.dial
	l.mu.Unlock()
	if err := clientapi.CheckService(ip, runtimeID, nodes); err != nil {
		buf := &bytes.Buffer{}
		_ = json.NewEncoder(buf).Encode(map[string]string{"error": err.Error()})
		return nil, http.StatusBadRequest, buf.Bytes()
	}
	if dial == nil {
		buf := &bytes.Buffer{}
		_ = json.NewEncoder(buf).Encode(map[string]string{"error": fallback})
		return nil, http.StatusBadGateway, buf.Bytes()
	}
	return dial, 0, nil
}

func serviceReply(status int, reply []byte, err error, fallback string) (int, []byte) {
	if err != nil {
		buf := &bytes.Buffer{}
		_ = json.NewEncoder(buf).Encode(map[string]string{"error": fallback})
		return http.StatusBadGateway, buf.Bytes()
	}
	if status == http.StatusOK {
		return http.StatusOK, reply
	}
	text := strings.TrimSpace(string(reply))
	if text == "" {
		text = fallback
	}
	buf := &bytes.Buffer{}
	_ = json.NewEncoder(buf).Encode(map[string]string{"error": text})
	if status == http.StatusBadRequest {
		return http.StatusBadRequest, buf.Bytes()
	}
	return http.StatusBadGateway, buf.Bytes()
}

func (l *Live) publish(ctx context.Context, client *local.Client, requested string) {
	query, cancel := context.WithTimeout(ctx, 3*time.Second)
	defer cancel()
	status, err := client.Status(query)
	if err != nil || status == nil {
		return
	}
	doc := statusdoc.Build("", "", nil)
	doc.Runtime = upgrade.Current("client")
	self := clientapi.Node{Hostname: requested, Self: true}
	if status.Self != nil {
		doc = statusdoc.Build(status.Self.HostName, status.Self.DNSName, status.Self.TailscaleIPs)
		doc.Runtime = upgrade.Current("client")
		self = clientapi.Node{Hostname: doc.Hostname, DNSName: doc.DNSName, TailscaleIPs: doc.TailscaleIPs, Self: true}
	}
	doc = statusdoc.WithLocalIPs(doc, localaddr.List())
	doc = statusdoc.WithVersion(doc, appver.Current())
	ips := clientapi.NonNil(doc.TailscaleIPs)
	online := clientapi.SessionOnline(status.BackendState, ips)
	self.Online = online
	var peers []clientapi.Node
	for _, peer := range status.Peer {
		if peer == nil {
			continue
		}
		peerDoc := statusdoc.Build(peer.HostName, peer.DNSName, peer.TailscaleIPs)
		peers = append(peers, clientapi.Node{
			Hostname: peerDoc.Hostname, DNSName: peerDoc.DNSName,
			TailscaleIPs: peerDoc.TailscaleIPs, Online: peer.Online,
		})
	}
	stored := store.ReadAuthKey(l.dir)
	l.mu.Lock()
	if l.loggedOut {
		l.mu.Unlock()
		return
	}
	l.snap = clientapi.Snapshot{
		Session: clientapi.Session{
			BackendState: status.BackendState, Online: online, Hostname: self.Hostname,
			RequestedHostname: requested, TailscaleIPs: ips, LoginURL: status.AuthURL,
			AuthKeyConfigured: stored != "", AuthKeyMasked: store.MaskAuthKey(stored),
		},
		Nodes: clientapi.OrderNodes(self, peers), SelfStatus: doc,
	}
	l.mu.Unlock()
}

func tailStatus(client *local.Client) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/status" {
			http.NotFound(w, r)
			return
		}
		if r.Method != http.MethodGet {
			w.Header().Set("Allow", http.MethodGet)
			http.Error(w, "method not allowed\n", http.StatusMethodNotAllowed)
			return
		}
		ctx, cancel := context.WithTimeout(r.Context(), 3*time.Second)
		defer cancel()
		status, err := client.Status(ctx)
		doc := statusdoc.Build("", "", nil)
		doc.Runtime = upgrade.Current("client")
		if err == nil && status != nil && status.Self != nil {
			doc = statusdoc.Build(status.Self.HostName, status.Self.DNSName, status.Self.TailscaleIPs)
			doc.Runtime = upgrade.Current("client")
		}
		doc = statusdoc.WithLocalIPs(doc, localaddr.List())
		doc = statusdoc.WithVersion(doc, appver.Current())
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(doc)
	})
}
