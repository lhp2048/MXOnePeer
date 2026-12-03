package product

import (
	"encoding/json"
	"io"
	"net/http"
	"strings"
	"time"
)

func Routes(next http.Handler, stateDir string) http.Handler {
	store := &Store{Dir: stateDir}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/services":
			serveServices(w, r, store)
		case "/services/action":
			serveAction(w, r, store)
		default:
			if next == nil {
				http.NotFound(w, r)
				return
			}
			next.ServeHTTP(w, r)
		}
	})
}

func serveServices(w http.ResponseWriter, r *http.Request, store *Store) {
	switch r.Method {
	case http.MethodGet:
		writeJSON(w, http.StatusOK, map[string]any{"services": store.List()})
	case http.MethodPost:
		action := r.Header.Get("X-Mx-Action")
		filename := r.Header.Get("X-Mx-Filename")
		if filename == "" {
			filename = "package.zip"
		}
		body, err := io.ReadAll(http.MaxBytesReader(w, r.Body, MaxBytes))
		if err != nil {
			http.Error(w, "包的内容不正确\n", http.StatusBadRequest)
			return
		}
		ctx, cancel := contextWith(r, 10*time.Minute)
		defer cancel()
		writeStream(w, func(emit func(string, string)) error {
			_, err := store.apply(ctx, body, filename, action, emit)
			return err
		})
	default:
		w.Header().Set("Allow", "GET, POST")
		http.Error(w, "method not allowed\n", http.StatusMethodNotAllowed)
	}
}

func serveAction(w http.ResponseWriter, r *http.Request, store *Store) {
	if r.Method != http.MethodPost {
		w.Header().Set("Allow", http.MethodPost)
		http.Error(w, "method not allowed\n", http.StatusMethodNotAllowed)
		return
	}
	var req struct {
		ID     string `json:"id"`
		Action string `json:"action"`
	}
	if json.NewDecoder(io.LimitReader(r.Body, 1<<16)).Decode(&req) != nil {
		http.Error(w, "动作不正确\n", http.StatusBadRequest)
		return
	}
	action := strings.TrimSpace(req.Action)
	limit := time.Minute
	if action == "uninstall" {
		limit = 10 * time.Minute
	}
	ctx, cancel := contextWith(r, limit)
	defer cancel()
	if action == "uninstall" {
		writeStream(w, func(emit func(string, string)) error {
			_, err := store.action(ctx, strings.TrimSpace(req.ID), action, emit)
			return err
		})
		return
	}
	output, err := store.Action(ctx, strings.TrimSpace(req.ID), action)
	if err != nil {
		http.Error(w, err.Error()+"\n", http.StatusBadRequest)
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{"output": output})
}

func writeStream(w http.ResponseWriter, work func(func(string, string)) error) {
	w.Header().Set("Content-Type", "application/x-ndjson")
	w.Header().Set("Cache-Control", "no-cache")
	w.WriteHeader(http.StatusOK)
	flusher, _ := w.(http.Flusher)
	enc := json.NewEncoder(w)
	flush := func() {
		if flusher != nil {
			flusher.Flush()
		}
	}
	emit := func(kind, text string) {
		payload := map[string]string{"stage": text}
		if kind == "log" {
			payload = map[string]string{"log": text}
		}
		_ = enc.Encode(payload)
		flush()
	}
	if err := work(emit); err != nil {
		_ = enc.Encode(map[string]string{"error": err.Error()})
		flush()
		return
	}
	_ = enc.Encode(map[string]bool{"ok": true})
	flush()
}

func writeJSON(w http.ResponseWriter, status int, value any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(value)
}
