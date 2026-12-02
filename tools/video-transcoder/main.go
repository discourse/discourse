package main

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"log"
	"math"
	"net/http"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"sync"
	"time"
)

const (
	protocolVersion = "v1"
	maxTimestampAge = 300
)

type Server struct {
	sharedSecret string
	workDir      string
	maxWorkers   int
	sem          chan struct{}
	encoders     []string

	mu   sync.RWMutex
	jobs map[string]*JobState
}

type JobState struct {
	JobID           string             `json:"job_id"`
	State           string             `json:"state"`
	ProgressPercent int                `json:"progress_percent"`
	ErrorCode       string             `json:"error_code,omitempty"`
	ErrorMessage    string             `json:"error_message,omitempty"`
	cancel          context.CancelFunc `json:"-"`
}

func NewServer(sharedSecret, workDir string, maxWorkers int) *Server {
	if maxWorkers < 1 {
		maxWorkers = 2
	}
	return &Server{
		sharedSecret: sharedSecret,
		workDir:      workDir,
		maxWorkers:   maxWorkers,
		sem:          make(chan struct{}, maxWorkers),
		encoders:     detectAvailableEncoders(),
		jobs:         make(map[string]*JobState),
	}
}

func (s *Server) Routes() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("/v1/health", s.withAuth(s.handleHealth))
	mux.HandleFunc("/v1/jobs", s.withAuth(s.handleJobs))
	mux.HandleFunc("/v1/jobs/", s.withAuth(s.handleJobByID))
	return mux
}

func (s *Server) withAuth(next func(http.ResponseWriter, *http.Request, []byte)) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		body, err := io.ReadAll(io.LimitReader(r.Body, 4<<20))
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "failed to read body"})
			return
		}

		tsRaw := r.Header.Get("X-Discourse-Video-Timestamp")
		sig := r.Header.Get("X-Discourse-Video-Signature")
		if !verifyHMAC(s.sharedSecret, tsRaw, r.Method, r.URL.Path, body, sig, time.Now().Unix()) {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "invalid signature"})
			return
		}

		next(w, r, body)
	}
}

// The signature covers the method and path along with the body, so a captured
// request cannot be replayed against another endpoint.
func verifyHMAC(secret, tsRaw, method, path string, body []byte, signature string, nowUnix int64) bool {
	if secret == "" || signature == "" {
		return false
	}
	ts, err := strconv.ParseInt(tsRaw, 10, 64)
	if err != nil || ts <= 0 {
		return false
	}
	if math.Abs(float64(nowUnix-ts)) > maxTimestampAge {
		return false
	}
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write([]byte(tsRaw + "." + method + "\n" + path + "\n"))
	mac.Write(body)
	expected := hex.EncodeToString(mac.Sum(nil))
	return hmac.Equal([]byte(expected), []byte(signature))
}

func (s *Server) handleHealth(w http.ResponseWriter, r *http.Request, _ []byte) {
	if r.Method != http.MethodGet {
		w.WriteHeader(http.StatusMethodNotAllowed)
		return
	}
	s.mu.RLock()
	active := 0
	for _, j := range s.jobs {
		if j.State == "queued" || j.State == "probing" || j.State == "processing" {
			active++
		}
	}
	s.mu.RUnlock()

	writeJSON(w, http.StatusOK, map[string]any{
		"ok":               true,
		"protocol_version": protocolVersion,
		"encoders":         s.encoders,
		"queue_depth":      active,
		"max_workers":      s.maxWorkers,
	})
}

func (s *Server) handleJobs(w http.ResponseWriter, r *http.Request, body []byte) {
	if r.Method != http.MethodPost {
		w.WriteHeader(http.StatusMethodNotAllowed)
		return
	}

	var req JobRequest
	if err := json.Unmarshal(body, &req); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid json payload"})
		return
	}
	if req.JobID == "" || req.Input.URL == "" || req.Callbacks.CompleteURL == "" {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "job_id, input.url, and callbacks.complete_url are required"})
		return
	}

	ctx, cancel := context.WithCancel(context.Background())
	state := &JobState{
		JobID:  req.JobID,
		State:  "queued",
		cancel: cancel,
	}

	s.mu.Lock()
	s.jobs[req.JobID] = state
	s.mu.Unlock()

	go s.runJob(ctx, req)

	writeJSON(w, http.StatusAccepted, map[string]string{
		"job_id": req.JobID,
		"state":  "queued",
	})
}

func (s *Server) handleJobByID(w http.ResponseWriter, r *http.Request, _ []byte) {
	jobID := strings.TrimPrefix(r.URL.Path, "/v1/jobs/")
	if jobID == "" {
		w.WriteHeader(http.StatusNotFound)
		return
	}

	s.mu.RLock()
	job, ok := s.jobs[jobID]
	s.mu.RUnlock()
	if !ok {
		writeJSON(w, http.StatusNotFound, map[string]string{"error": "job not found"})
		return
	}

	switch r.Method {
	case http.MethodGet:
		s.mu.RLock()
		snapshot := *job
		s.mu.RUnlock()
		writeJSON(w, http.StatusOK, snapshot)
	case http.MethodDelete:
		s.mu.Lock()
		if job.cancel != nil {
			job.cancel()
		}
		job.State = "cancelled"
		s.mu.Unlock()
		writeJSON(w, http.StatusOK, map[string]string{"job_id": jobID, "state": "cancelled"})
	default:
		w.WriteHeader(http.StatusMethodNotAllowed)
	}
}

func (s *Server) updateJobState(jobID, state string, pct int, errCode, errMsg string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if j, ok := s.jobs[jobID]; ok {
		j.State = state
		j.ProgressPercent = pct
		j.ErrorCode = errCode
		j.ErrorMessage = errMsg
	}
}

func (s *Server) runJob(ctx context.Context, req JobRequest) {
	select {
	case s.sem <- struct{}{}:
		defer func() { <-s.sem }()
	case <-ctx.Done():
		return
	}

	if err := executeTranscodeJob(ctx, s, req); err != nil {
		if errors.Is(err, context.Canceled) {
			return
		}
		log.Printf("job %s failed: %v", req.JobID, err)
		code := "transcode_failed"
		if errors.Is(err, errAbortedByDiscourse) {
			code = "aborted"
		}
		s.updateJobState(req.JobID, "failed", 0, code, err.Error())
		if !errors.Is(err, errAbortedByDiscourse) {
			_ = postCallbackJSON(ctx, req.Callbacks.CompleteURL, req.Callbacks.Token, map[string]any{
				"state":         "failed",
				"error_code":    code,
				"error_message": err.Error(),
			})
		}
	}
}

func detectAvailableEncoders() []string {
	out, err := exec.Command("ffmpeg", "-hide_banner", "-encoders").Output()
	if err != nil {
		return []string{}
	}
	text := string(out)
	candidates := []string{"libx264", "h264_nvenc", "h264_vaapi", "h264_qsv", "libsvtav1", "libx265"}
	var found []string
	for _, c := range candidates {
		if strings.Contains(text, c) {
			found = append(found, c)
		}
	}
	return found
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

func main() {
	addr := os.Getenv("TRANSCODER_LISTEN_ADDR")
	if addr == "" {
		addr = ":8090"
	}
	secret := os.Getenv("TRANSCODER_SHARED_SECRET")
	if secret == "" {
		log.Fatal("TRANSCODER_SHARED_SECRET is required")
	}
	workDir := os.Getenv("TRANSCODER_WORK_DIR")
	if workDir == "" {
		workDir = os.TempDir()
	}
	maxWorkers := 2
	if raw := os.Getenv("TRANSCODER_MAX_WORKERS"); raw != "" {
		if n, err := strconv.Atoi(raw); err == nil && n > 0 {
			maxWorkers = n
		}
	}

	srv := NewServer(secret, workDir, maxWorkers)
	httpServer := &http.Server{
		Addr:              addr,
		Handler:           srv.Routes(),
		ReadHeaderTimeout: 15 * time.Second,
	}

	log.Printf("discourse video-transcoder (%s) listening on %s (workers=%d, encoders=%v)",
		protocolVersion, addr, maxWorkers, srv.encoders)
	if err := httpServer.ListenAndServe(); err != nil {
		log.Fatal(err)
	}
}
