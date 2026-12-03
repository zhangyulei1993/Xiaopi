package httpapi

import (
	"bytes"
	"context"
	"io"
	"mime/multipart"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

func TestNormalizeAlbumVideo(t *testing.T) {
	for _, tool := range []string{"ffmpeg", "ffprobe"} {
		if _, err := exec.LookPath(tool); err != nil {
			t.Skip(tool + " unavailable")
		}
	}
	for _, format := range []string{"mov", "mp4", "3gp"} {
		t.Run(format, func(t *testing.T) {
			path := filepath.Join(t.TempDir(), "sample."+format)
			codec := "mpeg4"
			if format == "mov" {
				codec = "libx265"
			}
			if out, err := exec.Command("ffmpeg", "-v", "error", "-f", "lavfi", "-i", "color=s=160x120:d=0.2", "-c:v", codec, path).CombinedOutput(); err != nil {
				t.Fatalf("create fixture: %v %s", err, out)
			}
			input, err := os.Open(path)
			if err != nil {
				t.Fatal(err)
			}
			defer input.Close()
			file, cleanup, err := normalizeAlbumVideo(context.Background(), input, 1<<20)
			if err != nil {
				t.Fatal(err)
			}
			defer cleanup()
			out, err := exec.Command("ffprobe", "-v", "error", "-select_streams", "v:0",
				"-show_entries", "stream=codec_name,pix_fmt", "-of", "default=nw=1", file.Name()).CombinedOutput()
			if err != nil || !strings.Contains(string(out), "codec_name=h264") || !strings.Contains(string(out), "pix_fmt=yuv420p") {
				t.Fatalf("unexpected output: %v %s", err, out)
			}
		})
	}
}

func TestAlbumVideoUploadHTTP(t *testing.T) {
	if _, err := exec.LookPath("ffmpeg"); err != nil {
		t.Skip("ffmpeg unavailable")
	}
	storage := t.TempDir()
	t.Setenv("FILE_STORAGE_LOCAL_PATH", storage)
	source := filepath.Join(t.TempDir(), "iphone.mov")
	if out, err := exec.Command("ffmpeg", "-v", "error", "-f", "lavfi", "-i", "color=s=160x120:d=0.2", "-c:v", "libx265", source).CombinedOutput(); err != nil {
		t.Fatalf("create MOV fixture: %v %s", err, out)
	}
	upload := func(name string, data io.Reader) *httptest.ResponseRecorder {
		t.Helper()
		var body bytes.Buffer
		form := multipart.NewWriter(&body)
		if err := form.WriteField("mediaType", "video"); err != nil {
			t.Fatal(err)
		}
		part, err := form.CreateFormFile("file", name)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := io.Copy(part, data); err != nil {
			t.Fatal(err)
		}
		if err := form.Close(); err != nil {
			t.Fatal(err)
		}
		req := httptest.NewRequest("POST", "/api/v1/media/upload", &body)
		req.Header.Set("Content-Type", form.FormDataContentType())
		res := httptest.NewRecorder()
		(&Server{}).uploadMedia(res, req)
		return res
	}
	file, err := os.Open(source)
	if err != nil {
		t.Fatal(err)
	}
	defer file.Close()
	if res := upload("iphone.mov", file); res.Code != 201 {
		t.Fatalf("valid MOV: got %d %s", res.Code, res.Body)
	}
	if res := upload("renamed.mp4", strings.NewReader("not video")); res.Code != 415 {
		t.Fatalf("invalid content: got %d %s", res.Code, res.Body)
	}
	if res := upload("broken.mov", strings.NewReader("\x00\x00\x00\x10ftypqt  ")); res.Code != 422 {
		t.Fatalf("broken container: got %d %s", res.Code, res.Body)
	}
	if res := upload("oversize.mov", bytes.NewReader(make([]byte, (40<<20)+1))); res.Code != 400 {
		t.Fatalf("oversize video: got %d %s", res.Code, res.Body)
	}
	files, err := os.ReadDir(storage)
	if err != nil || len(files) != 1 || filepath.Ext(files[0].Name()) != ".mp4" {
		t.Fatalf("expected one converted MP4 and no failed uploads: %v %v", files, err)
	}
}
