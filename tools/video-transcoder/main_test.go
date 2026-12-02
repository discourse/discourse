package main

import (
	"bytes"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"
)

func TestComputeCappedLadderNeverUpscales(t *testing.T) {
	got := computeCappedLadder(720, 1080, []int{360, 540, 720, 1080})
	want := []int{360, 540, 720}
	if len(got) != len(want) {
		t.Fatalf("got %v, want %v", got, want)
	}
	for i := range want {
		if got[i] != want[i] {
			t.Fatalf("got %v, want %v", got, want)
		}
	}

	small := computeCappedLadder(240, 1080, []int{360, 720})
	if len(small) != 1 || small[0] != 240 {
		t.Fatalf("expected source height fallback [240], got %v", small)
	}
}

func signedRequest(t *testing.T, secret, method, url, path string, body []byte) *http.Request {
	t.Helper()
	ts := strconv.FormatInt(time.Now().Unix(), 10)
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write([]byte(ts + "." + method + "\n" + path + "\n"))
	mac.Write(body)

	req, err := http.NewRequest(method, url+path, bytes.NewReader(body))
	if err != nil {
		t.Fatal(err)
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("X-Discourse-Video-Timestamp", ts)
	req.Header.Set("X-Discourse-Video-Signature", hex.EncodeToString(mac.Sum(nil)))
	return req
}

func TestRejectsUnsignedRequestsWithoutSecret(t *testing.T) {
	srv := NewServer("", t.TempDir(), 1)
	ts := httptest.NewServer(srv.Routes())
	defer ts.Close()

	resp, err := http.DefaultClient.Do(signedRequest(t, "", http.MethodGet, ts.URL, "/v1/health", nil))
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusUnauthorized {
		t.Fatalf("expected 401 when no secret is configured, got %d", resp.StatusCode)
	}
}

func TestSignatureIsBoundToMethodAndPath(t *testing.T) {
	srv := NewServer("super_secret", t.TempDir(), 1)
	ts := httptest.NewServer(srv.Routes())
	defer ts.Close()

	health := signedRequest(t, "super_secret", http.MethodGet, ts.URL, "/v1/health", nil)
	replay, _ := http.NewRequest(http.MethodDelete, ts.URL+"/v1/jobs/some_job", nil)
	replay.Header = health.Header.Clone()

	resp, err := http.DefaultClient.Do(replay)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusUnauthorized {
		t.Fatalf("expected a replayed signature to be rejected, got %d", resp.StatusCode)
	}
}

func TestVerifyHMACAndHealthEndpoint(t *testing.T) {
	srv := NewServer("super_secret", t.TempDir(), 2)
	ts := httptest.NewServer(srv.Routes())
	defer ts.Close()

	// Unsigned request rejected
	resp, err := http.Get(ts.URL + "/v1/health")
	if err != nil {
		t.Fatal(err)
	}
	if resp.StatusCode != http.StatusUnauthorized {
		t.Fatalf("expected 401, got %d", resp.StatusCode)
	}

	// Properly signed request accepted
	req := signedRequest(t, "super_secret", http.MethodGet, ts.URL, "/v1/health", nil)
	resp2, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer resp2.Body.Close()
	if resp2.StatusCode != http.StatusOK {
		t.Fatalf("expected 200, got %d", resp2.StatusCode)
	}
}

func TestEndToEndFFmpegCMAFHLSTranscode(t *testing.T) {
	if _, err := exec.LookPath("ffmpeg"); err != nil {
		t.Skip("ffmpeg not available")
	}

	// Synthesize a real 2-second 640x360 test video with audio via FFmpeg
	tmp := t.TempDir()
	srcVideo := filepath.Join(tmp, "sample.mp4")
	gen := exec.Command(
		"ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
		"-f", "lavfi", "-i", "testsrc=duration=2:size=640x360:rate=24",
		"-f", "lavfi", "-i", "sine=frequency=440:duration=2",
		"-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac",
		srcVideo,
	)
	if out, err := gen.CombinedOutput(); err != nil {
		t.Fatalf("generate test video: %v (%s)", err, string(out))
	}

	// Mock Discourse callback & presigned PUT receiver
	var mu sync.Mutex
	uploaded := map[string][]byte{}
	var completed map[string]any
	done := make(chan struct{}, 1)

	var discourseServer *httptest.Server
	discourseServer = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case r.URL.Path == "/source.mp4":
			http.ServeFile(w, r, srcVideo)
		case r.URL.Path == "/presign":
			var body struct {
				Files []PresignFile `json:"files"`
			}
			_ = json.NewDecoder(r.Body).Decode(&body)
			var uploads []map[string]any
			for _, f := range body.Files {
				uploads = append(uploads, map[string]any{
					"path":    f.Path,
					"method":  "PUT",
					"url":     discourseServer.URL + "/put/" + f.Path,
					"headers": map[string]string{"Content-Type": f.ContentType},
				})
			}
			writeJSON(w, http.StatusOK, map[string]any{"uploads": uploads})
		case strings.HasPrefix(r.URL.Path, "/put/"):
			rel := strings.TrimPrefix(r.URL.Path, "/put/")
			data, _ := io.ReadAll(r.Body)
			mu.Lock()
			uploaded[rel] = data
			mu.Unlock()
			w.WriteHeader(http.StatusOK)
		case r.URL.Path == "/progress":
			writeJSON(w, http.StatusOK, map[string]any{"ok": true, "abort": false})
		case r.URL.Path == "/complete":
			var body map[string]any
			_ = json.NewDecoder(r.Body).Decode(&body)
			mu.Lock()
			completed = body
			mu.Unlock()
			writeJSON(w, http.StatusOK, map[string]any{"ok": true})
			select {
			case done <- struct{}{}:
			default:
			}
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer discourseServer.Close()

	srv := NewServer("e2e_secret", t.TempDir(), 1)
	workerServer := httptest.NewServer(srv.Routes())
	defer workerServer.Close()

	jobPayload, _ := json.Marshal(JobRequest{
		JobID: "job_e2e_1",
		Input: JobInput{
			URL:      discourseServer.URL + "/source.mp4",
			Filename: "sample.mp4",
		},
		Profile: JobProfile{
			Packaging:          "cmaf_hls",
			SegmentDurationSec: 2,
			MaxHeight:          1080,
			LadderHeights:      []int{360, 720, 1080},
			RateControl:        RateControlSpec{Mode: "crf", CRF: 26},
			HDRToSDR:           true,
			Audio:              AudioSpec{Codec: "aac", BitrateKbps: 96, Channels: 2},
			Poster:             PosterSpec{Format: "jpg", Width: 640, SkipBlackFrames: true},
			Storyboard:         StoryboardSpec{Enabled: true, IntervalSec: 1, ThumbWidth: 160, Columns: 2},
			FallbackMP4:        FallbackMP4Spec{Enabled: true, MaxHeight: 720},
			Limits:             LimitsSpec{MaxDurationSec: 60},
		},
		Callbacks: JobCallbacks{
			Token:             "cb_tok_1",
			PresignOutputsURL: discourseServer.URL + "/presign",
			ProgressURL:       discourseServer.URL + "/progress",
			CompleteURL:       discourseServer.URL + "/complete",
		},
	})

	resp, err := http.DefaultClient.Do(
		signedRequest(t, "e2e_secret", http.MethodPost, workerServer.URL, "/v1/jobs", jobPayload),
	)
	if err != nil {
		t.Fatal(err)
	}
	if resp.StatusCode != http.StatusAccepted {
		t.Fatalf("expected 202, got %d", resp.StatusCode)
	}

	select {
	case <-done:
	case <-time.After(30 * time.Second):
		t.Fatal("timed out waiting for FFmpeg transcode completion")
	}

	mu.Lock()
	defer mu.Unlock()

	if completed["state"] != "ready" {
		t.Fatalf("expected ready state, got %+v", completed)
	}
	requiredFiles := []string{"master.m3u8", "360p/index.m3u8", "360p/init.mp4", "poster.jpg", "storyboard.vtt", "sprite_0.jpg", "fallback_720p.mp4"}
	for _, f := range requiredFiles {
		if len(uploaded[f]) == 0 {
			t.Errorf("expected non-empty output file %q, uploaded keys: %v", f, mapKeys(uploaded))
		}
	}
	if !strings.Contains(string(uploaded["master.m3u8"]), "360p/index.m3u8") {
		t.Errorf("master.m3u8 missing 360p variant: %s", string(uploaded["master.m3u8"]))
	}
	if !strings.Contains(string(uploaded["storyboard.vtt"]), "sprite_0.jpg#xywh=") {
		t.Errorf("storyboard.vtt missing xywh cues: %s", string(uploaded["storyboard.vtt"]))
	}
	if _, exists := uploaded["720p/index.m3u8"]; exists {
		t.Errorf("should not upscale 360p input to 720p")
	}
	_ = os.Remove(srcVideo)
}

func mapKeys(m map[string][]byte) []string {
	keys := make([]string, 0, len(m))
	for k := range m {
		keys = append(keys, k)
	}
	return keys
}
