#!/bin/bash
# =============================================================================
# AV1 Video Processor — Auto-encodes videos dropped into the Meets folder
# Usage:
#   ./process-video.sh                  # Process all unprocessed videos
#   ./process-video.sh video.mp4        # Process a specific file
#   ./process-video.sh --watch          # Watch mode (continuous)
# =============================================================================

MEETS_DIR="$(cd "$(dirname "$0")" && pwd)"
PROCESSED_DIR="$MEETS_DIR/Processed"
LOCK_FILE="$MEETS_DIR/.processing.lock"
LOG_FILE="$MEETS_DIR/.process.log"

# AV1 encoding settings (optimized for screen share / calls)
CRF=35
PRESET=6
FPS=15
AUDIO_CHANNELS=1
AUDIO_RATE=24000
AUDIO_BITRATE=48k

AUDIO_DIR="$MEETS_DIR/Audio"

mkdir -p "$PROCESSED_DIR" "$AUDIO_DIR"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "$LOG_FILE"
}

process_file() {
    local input="$1"
    local filename=$(basename "$input")
    local name="${filename%.*}"
    local ext="${filename##*.}"
    local output="$PROCESSED_DIR/${name}-av1.mp4"

    # Skip if already processed
    if [[ -f "$output" ]]; then
        log "SKIP: Already processed — $filename"
        return 0
    fi

    # Skip tiny files (likely still copying)
    local size=$(stat -f%z "$input" 2>/dev/null || echo 0)
    if [[ $size -lt 1048576 ]]; then
        log "SKIP: File too small (still copying?) — $filename ($size bytes)"
        return 0
    fi

    # Wait for file to finish copying (size stable for 3 seconds)
    local prev_size=0
    while [[ $size -ne $prev_size ]]; do
        prev_size=$size
        sleep 3
        size=$(stat -f%z "$input" 2>/dev/null || echo 0)
    done

    local input_size_mb=$((size / 1048576))
    local audio_output="$AUDIO_DIR/${name}.aac"
    log "START: $filename (${input_size_mb} MB)"
    local start_time=$(date +%s)

    # Extract full-quality audio (instant, I/O-bound) in parallel with AV1 encoding (slow, CPU-bound)
    local audio_pid=0
    if [[ ! -f "$audio_output" ]]; then
        ffmpeg -y -i "$input" -vn -c:a copy "$audio_output" 2>/dev/null &
        audio_pid=$!
        log "AUDIO: Extracting in parallel (PID $audio_pid) → ${name}.aac"
    else
        log "AUDIO: Already extracted — ${name}.aac"
    fi

    ffmpeg -y -i "$input" \
        -c:v libsvtav1 -crf $CRF -preset $PRESET \
        -r $FPS \
        -c:a aac -ac $AUDIO_CHANNELS -ar $AUDIO_RATE -b:a $AUDIO_BITRATE \
        "$output" 2>/dev/null
    local video_status=$?

    # Wait for audio extraction if still running
    local audio_status=0
    if [[ $audio_pid -ne 0 ]]; then
        wait $audio_pid
        audio_status=$?
    fi

    if [[ $video_status -eq 0 ]]; then
        local end_time=$(date +%s)
        local elapsed=$(( end_time - start_time ))
        local output_size=$(stat -f%z "$output" 2>/dev/null || echo 0)
        local output_size_mb=$((output_size / 1048576))
        local reduction=$(( 100 - (output_size * 100 / size) ))

        local audio_msg=""
        if [[ $audio_status -eq 0 ]]; then
            local audio_size=$(stat -f%z "$audio_output" 2>/dev/null || echo 0)
            local audio_size_mb=$((audio_size / 1048576))
            audio_msg=" | Audio: ${audio_size_mb}MB"
        else
            audio_msg=" | Audio: FAILED"
            rm -f "$audio_output"
        fi

        log "DONE: $filename → ${name}-av1.mp4 | ${input_size_mb}MB → ${output_size_mb}MB (-${reduction}%) | ${elapsed}s${audio_msg}"

        # macOS notification
        osascript -e "display notification \"${input_size_mb}MB → ${output_size_mb}MB (-${reduction}%) in ${elapsed}s\" with title \"Video Processed\" subtitle \"$filename\"" 2>/dev/null
    else
        log "ERROR: Failed to process $filename"
        rm -f "$output"
        return 1
    fi
}

process_all() {
    local count=0
    for f in "$MEETS_DIR"/*.{mp4,mkv,mov,avi,webm} 2>/dev/null; do
        [[ -f "$f" ]] || continue
        process_file "$f"
        ((count++))
    done
    if [[ $count -eq 0 ]]; then
        log "No video files found in $MEETS_DIR"
    fi
}

watch_mode() {
    log "WATCH: Monitoring $MEETS_DIR for new videos... (Ctrl+C to stop)"
    fswatch -0 --include='\.mp4$|\.mkv$|\.mov$|\.avi$|\.webm$' --exclude='.*' "$MEETS_DIR" | while read -d "" event; do
        [[ -f "$event" ]] || continue
        # Avoid processing files in Processed subfolder
        [[ "$event" == "$PROCESSED_DIR"* ]] && continue
        sleep 2  # brief pause to let file finish writing
        process_file "$event"
    done
}

# --- Main ---
case "${1:-}" in
    --watch|-w)
        if ! command -v fswatch &>/dev/null; then
            echo "fswatch not found. Install with: brew install fswatch"
            echo "Falling back to poll mode (checking every 30s)..."
            while true; do
                process_all
                sleep 30
            done
        else
            watch_mode
        fi
        ;;
    "")
        process_all
        ;;
    *)
        if [[ -f "$1" ]]; then
            process_file "$1"
        else
            echo "File not found: $1"
            exit 1
        fi
        ;;
esac
