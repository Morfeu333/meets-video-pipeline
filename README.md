# Meets — Video Compression Pipeline

Automated video compression pipeline optimized for meeting recordings, screen shares, and call recordings. Reduces file sizes by up to **81%** without perceptible quality loss using AV1 encoding.

## Results

Tested with a 26-minute 1080p meeting recording:

| Version | Codec | Size | Bitrate | Reduction |
|---------|-------|------|---------|-----------|
| Original | H.264 24fps stereo | **274 MB** | 1454 kbps | — |
| HEVC (Apple HW) | HEVC 24fps stereo | **124 MB** | 659 kbps | -55% |
| **AV1 (final)** | AV1 15fps mono | **53 MB** | 280 kbps | **-81%** |

## How It Works

The pipeline applies three independent optimizations:

1. **AV1 codec** (libsvtav1) — ~40-50% smaller than HEVC at the same quality
2. **Framerate reduction** (24fps → 15fps) — screen share content is mostly static
3. **Audio optimization** (stereo 48kHz → mono 24kHz 48kbps) — voice calls don't need stereo

In parallel with video compression, the script extracts **full-quality audio** from the original file (before any degradation) for transcription purposes.

## Folder Structure

```
Meets/
├── process-video.sh    # Main processing script
├── Audio/              # Extracted full-quality audio (for transcription)
├── Processed/          # Compressed AV1 videos
└── *.mp4               # Drop video files here
```

## Requirements

- **ffmpeg** with `libsvtav1` support
- **fswatch** (optional, for real-time watch mode)

### macOS

```bash
brew install ffmpeg fswatch
```

### Linux (Ubuntu/Debian)

```bash
apt install ffmpeg
# fswatch: apt install fswatch  (or build from source)
```

> **Note**: AV1 encoding via libsvtav1 is pure software — no hardware dependency. It runs on any machine with ffmpeg. Performance scales linearly with CPU cores.

## Usage

### Process all videos in the folder

```bash
./process-video.sh
```

### Process a specific file

```bash
./process-video.sh recording.mp4
```

### Watch mode (auto-process new files)

```bash
./process-video.sh --watch
```

Watch mode monitors the folder using `fswatch` (real-time) or polling (30s fallback) and automatically processes any new video file dropped in.

## Encoding Settings

| Parameter | Value | Rationale |
|-----------|-------|-----------|
| Codec | libsvtav1 (AV1) | Best compression ratio available |
| CRF | 35 | Quality-based encoding, visually lossless for screen content |
| Preset | 6 | Balanced speed/compression (1=slow/best, 13=fast/worst) |
| FPS | 15 | Sufficient for screen share, saves ~35% bitrate |
| Audio codec | AAC | Universal compatibility |
| Audio channels | 1 (mono) | Voice calls are mono content |
| Audio sample rate | 24kHz | Human voice peaks at ~8kHz, 24kHz is more than enough |
| Audio bitrate | 48 kbps | Clean voice at this rate |

## Audio Extraction

The script extracts audio from the **original** file (not the compressed version) in parallel with video encoding. This ensures:

- **Full quality** — stereo 48kHz 128kbps (original) vs mono 24kHz 48kbps (compressed)
- **Zero time cost** — extraction is I/O-bound (~2s), encoding is CPU-bound (~11min), they don't compete
- **Transcription-ready** — higher quality audio produces better transcription results

## Performance

Encoding time scales with CPU cores and video duration:

| Machine | Cores | Time (26min video) |
|---------|-------|-------------------|
| Mac M4 | 10 | ~11 min |
| VPS 2 vCPU | 2 | ~40-50 min |
| VPS 4 vCPU | 4 | ~20-25 min |
| VPS 8 vCPU | 8 | ~12-15 min |

## Alternative Codecs

If AV1 is not available or you need faster processing:

```bash
# HEVC via Apple Silicon hardware encoder (Mac only, ~3 min)
ffmpeg -i input.mp4 -c:v hevc_videotoolbox -q:v 58 -tag:v hvc1 -c:a aac -b:a 96k output.mp4

# H.264 with stillimage tuning (universal, good for screen share)
ffmpeg -i input.mp4 -c:v libx264 -crf 23 -preset veryslow -tune stillimage -c:a aac -b:a 96k output.mp4

# VP9 (good for web/YouTube)
ffmpeg -i input.mp4 -c:v libvpx-vp9 -crf 32 -b:v 0 -c:a libopus -b:a 64k output.webm
```

| Codec | Size (from 274MB) | Speed | Compatibility |
|-------|-------------------|-------|---------------|
| **AV1** | **53 MB** (-81%) | Slow | Modern players/web |
| HEVC (HW) | 124 MB (-55%) | Fast (Mac only) | Good |
| HEVC (SW) | ~100 MB (-63%) | Slow | Good |
| VP9 | ~90 MB (-67%) | Very slow | Web/YouTube |
| H.264 tuned | ~135 MB (-51%) | Slow | Universal |

## Features

- Detects files still being copied (waits for size to stabilize)
- Skips already-processed files
- macOS desktop notifications on completion
- Logs all operations to `.process.log`
- Supports: mp4, mkv, mov, avi, webm

## License

MIT
