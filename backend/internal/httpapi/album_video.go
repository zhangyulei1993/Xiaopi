package httpapi

import (
	"context"
	"errors"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

var errAlbumVideoSize = errors.New("invalid converted video size")

var albumVideoSlots = make(chan struct{}, 1)

func normalizeAlbumVideo(ctx context.Context, source io.Reader, maxBytes int64) (*os.File, func(), error) {
	dir, err := os.MkdirTemp("", "xiaopi-album-video-")
	if err != nil {
		return nil, nil, err
	}
	cleanup := func() { _ = os.RemoveAll(dir) }
	inputPath := filepath.Join(dir, "input")
	input, err := os.Create(inputPath)
	if err != nil {
		cleanup()
		return nil, nil, err
	}
	_, err = io.Copy(input, source)
	closeErr := input.Close()
	if err == nil {
		err = closeErr
	}
	if err != nil {
		cleanup()
		return nil, nil, err
	}
	outputPath := filepath.Join(dir, "video.mp4")
	ctx, cancel := context.WithTimeout(ctx, 35*time.Second)
	defer cancel()
	durationOutput, err := exec.CommandContext(ctx, "ffprobe", "-v", "error", "-protocol_whitelist", "file", "-f", "mov",
		"-show_entries", "format=duration", "-of", "default=nw=1:nk=1", inputPath).Output()
	duration, parseErr := strconv.ParseFloat(strings.TrimSpace(string(durationOutput)), 64)
	if err != nil || parseErr != nil || !(duration > 0 && duration <= 60.1) {
		cleanup()
		return nil, nil, errors.New("invalid album video duration")
	}
	cmd := exec.CommandContext(ctx, "ffmpeg", "-nostdin", "-v", "error",
		"-protocol_whitelist", "file", "-f", "mov", "-threads", "2", "-i", inputPath,
		"-map", "0:v:0", "-map", "0:a:0?", "-t", "60.1", "-filter_threads", "1",
		"-vf", "scale=w='min(1280,iw)':h='min(1280,ih)':force_original_aspect_ratio=decrease:force_divisible_by=2,setsar=1",
		"-c:v", "libx264", "-preset", "ultrafast", "-threads", "2", "-pix_fmt", "yuv420p",
		"-crf", "24", "-maxrate", "4M", "-bufsize", "4M", "-c:a", "aac", "-b:a", "128k",
		"-movflags", "+faststart", outputPath)
	if err := cmd.Run(); err != nil {
		cleanup()
		return nil, nil, err
	}
	output, err := os.Open(outputPath)
	if err != nil {
		cleanup()
		return nil, nil, err
	}
	info, err := output.Stat()
	if err != nil || info.Size() == 0 || info.Size() > maxBytes {
		_ = output.Close()
		cleanup()
		return nil, nil, errAlbumVideoSize
	}
	return output, func() { _ = output.Close(); cleanup() }, nil
}
