#!/bin/bash

# ==============================================================================
#  Acid_Audio v1.0
#  Algorithmic 8-Bit Drum & Bass Sequencer / Streamer
#  Concept by VirusLox | Code by Gemini
# ==============================================================================

FILE_OUTPUT="Acid_Audio_saves.txt"
declare -a LAYERS=()
FULL_FORMULA=""
# Weighted mix operators: 50% OR (Merge), 25% XOR (Distort), 25% ADD (Boost)
readonly OPS=("|" "|" "^" "+")

TMP_DIR=""
COMPILED_BINARY=""
AUDIO_FIFO=""
GEN_PID=""
OUTPUT_PID=""
SESSION_ACTIVE=false

show_help() {
    local exit_code="${1:-0}"
    echo "=============================================================================="
    echo "     _         _    _   ___ _        _ _ "
    echo "    /_\  _ __ (_)__| | / __| |_  ___| | |"
    echo "   / _ \|/ _| |/ _\` | \__ \ ' \/ -_) | |"
    echo "  /_/ \_\__|_|_\__,_| |___/_||_\___|_|_|"
    echo ""
    echo "  Acid_Audio v1.0"
    echo "  Algorithmic 8-Bit Drum & Bass Sequencer / Streamer"
    echo "  Concept by VirusLox | Code by Gemini"
    echo "=============================================================================="
    echo ""
    echo "Usage: $0 [mode] [arguments]"
    echo ""
    echo "Available Modes:"
    echo ""
    echo "  (No arguments)       Start in Local Output mode (uses 'aplay')."
    echo "  <formula>            Start with a manual bytebeat formula (e.g., 't*4')."
    echo ""
    echo "  file [filename]      Record audio to a file."
    echo "                       If [filename] is omitted, saves as 'Acid_Audio_<date>_<time>.mp3'."
    echo ""
    echo "  srt <endpoint>       Stream audio via SRT protocol."
    echo "                       Example: $0 srt 127.0.0.1:9000"
    echo ""
    echo "  rtsp <endpoint>      Stream audio via RTSP protocol."
    echo "                       Example: $0 rtsp 192.168.1.10:8554/live"
    echo ""
    echo "  rtsps <endpoint>     Stream audio via RTSPS protocol."
    echo "                       Example: $0 rtsps 192.168.1.10:322/live"
    echo ""
    echo "  update, --update     Update the script from the official GitHub repository."
    echo "  help, --help, -h     Display this help message."
    echo ""
    exit "$exit_code"
}

self_update() {
    local update_url="https://raw.githubusercontent.com/viruslox/Acid_Shell/main/Acid_Audio.sh"
    local script_dir
    script_dir=$(dirname -- "$0")
    local temp_file

    echo "- Updating script from GitHub..."
    temp_file=$(mktemp -p "$script_dir" acid_update_tmp.XXXXXXXXXX) || {
        echo "Error: Failed to create temporary file in '$script_dir'." >&2
        exit 1
    }

    local dl_status=1
    if command -v curl &> /dev/null; then
        curl -fsL "$update_url" -o "$temp_file"
        dl_status=$?
    elif command -v wget &> /dev/null; then
        wget -q "$update_url" -O "$temp_file"
        dl_status=$?
    else
        echo "Error: Neither 'curl' nor 'wget' found. Cannot update." >&2
        rm -f "$temp_file"
        exit 1
    fi

    if [[ $dl_status -eq 0 && -s "$temp_file" ]]; then
        chmod +x "$temp_file"
        if mv "$temp_file" "$0"; then
            echo "- Update successful. Please restart the script."
            exit 0
        else
            echo "Error: Failed to replace the script (permission denied?)." >&2
            rm -f "$temp_file"
            exit 1
        fi
    else
        echo "Error: Update failed or downloaded file is empty." >&2
        rm -f "$temp_file"
        exit 1
    fi
}

validate_endpoint() {
    local regex='^[a-zA-Z0-9.:/@?&=_-]+$'
    if [[ ! "$1" =~ $regex ]]; then
        echo "Error: Invalid endpoint format." >&2
        exit 1
    fi
    if [[ "$1" == -* ]]; then
        echo "Error: Endpoint cannot start with a hyphen." >&2
        exit 1
    fi
}

validate_filename() {
    if [[ ! "$1" =~ ^[a-zA-Z0-9._-]+$ ]]; then
        echo "Error: Invalid characters in filename. Allowed: a-z A-Z 0-9 . _ -" >&2
        exit 1
    fi
    if [[ "$1" == -* ]]; then
        echo "Error: Filename cannot start with a hyphen." >&2
        exit 1
    fi
}

validate_formula() {
    local formula="$1"
    local allowed='^[0-9t +*/%&|^()<>~-]+$'

    if [[ ! "$formula" =~ [^[:space:]] ]]; then
        echo "Error: Formula cannot be empty." >&2
        return 1
    fi

    if [[ ! "$formula" =~ $allowed ]]; then
        echo "Error: Invalid characters in formula. Allowed: 0-9 t + - * / % & | ^ ( ) < > ~" >&2
        return 1
    fi

    # Verify balanced parentheses
    if ! printf '%s\n' "$formula" | awk '{
        len = length($0)
        parens = 0
        for (i = 1; i <= len; i++) {
            c = substr($0, i, 1)
            if (c == "(") parens++
            if (c == ")") parens--
            if (parens < 0) exit 1
        }
        if (parens != 0) exit 1
    }'; then
        echo "Error: Formula has unbalanced parentheses." >&2
        return 1
    fi

    return 0
}

# --- TOP-LEVEL COMMANDS ---
if [[ "${1:-}" == "help" || "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    show_help 0
elif [[ "${1:-}" == "update" || "${1:-}" == "--update" ]]; then
    self_update
fi

# --- OUTPUT CONFIGURATION ---
MODE_TYPE="local"
MODE_NAME="Local Output"
declare -a OUTPUT_CMD=(aplay -r 8000 -f U8 -q)

if [[ "${1:-}" == -* ]]; then
    echo "Error: Unknown option $1" >&2
    show_help 1

elif [[ "${1:-}" == "file" ]]; then
    if [[ -n "${2:-}" ]]; then
        FILENAME="$2"
        validate_filename "$FILENAME"
        if [[ "$FILENAME" != *.* ]]; then
            FILENAME="${FILENAME}.mp3"
        fi
    else
        FILENAME="Acid_Audio_$(date +%Y-%m-%d_%H-%M-%S).mp3"
    fi
    MODE_TYPE="ffmpeg"
    MODE_NAME="Recording to '$FILENAME'"
    OUTPUT_CMD=(ffmpeg -v quiet -y -f u8 -ar 8000 -ac 1 -i pipe:0 "$FILENAME")

elif [[ "${1:-}" == "srt" ]]; then
    if [[ -z "${2:-}" ]]; then
        echo "Error: SRT endpoint required." >&2
        show_help 1
    fi
    validate_endpoint "$2"
    ENDPOINT="$2"
    if [[ "$ENDPOINT" != srt://* ]]; then ENDPOINT="srt://$ENDPOINT"; fi
    MODE_TYPE="ffmpeg"
    MODE_NAME="SRT Stream to $ENDPOINT"
    OUTPUT_CMD=(ffmpeg -v quiet -f u8 -ar 8000 -ac 1 -i pipe:0 -c:a libmp3lame -b:a 128k -f mpegts "$ENDPOINT")

elif [[ "${1:-}" == "rtsp" ]]; then
    if [[ -z "${2:-}" ]]; then
        echo "Error: RTSP endpoint required." >&2
        show_help 1
    fi
    validate_endpoint "$2"
    ENDPOINT="$2"
    if [[ "$ENDPOINT" != rtsp://* ]]; then ENDPOINT="rtsp://$ENDPOINT"; fi
    MODE_TYPE="ffmpeg"
    MODE_NAME="RTSP Push to $ENDPOINT"
    OUTPUT_CMD=(ffmpeg -v quiet -f u8 -ar 8000 -ac 1 -i pipe:0 -c:a aac -b:a 128k -f rtsp "$ENDPOINT")

elif [[ "${1:-}" == "rtsps" ]]; then
    if [[ -z "${2:-}" ]]; then
        echo "Error: RTSPS endpoint required." >&2
        show_help 1
    fi
    validate_endpoint "$2"
    ENDPOINT="$2"
    if [[ "$ENDPOINT" != rtsps://* ]]; then ENDPOINT="rtsps://$ENDPOINT"; fi
    MODE_TYPE="ffmpeg"
    MODE_NAME="RTSPS Push to $ENDPOINT"
    OUTPUT_CMD=(ffmpeg -v quiet -f u8 -ar 8000 -ac 1 -i pipe:0 -c:a aac -b:a 128k -f rtsp "$ENDPOINT")
fi

# --- SYSTEM CHECKS ---
if ! command -v gcc &> /dev/null; then
    echo "Error: 'gcc' compiler not found." >&2
    exit 1
fi

if [[ "$MODE_TYPE" == "local" ]] && ! command -v aplay &> /dev/null; then
    echo "Error: 'aplay' (alsa-utils) not found." >&2
    exit 1
fi

if [[ "$MODE_TYPE" == "ffmpeg" ]] && ! command -v ffmpeg &> /dev/null; then
    echo "Error: 'ffmpeg' not found." >&2
    exit 1
fi

# Validate manual formula before initializing audio session
MANUAL_FORMULA=""
if [[ -n "${1:-}" && "$1" != "file" && "$1" != "rtsp" && "$1" != "srt" && "$1" != "rtsps" ]]; then
    validate_formula "$1" || exit 1
    MANUAL_FORMULA="$1"
fi

# --- CLEANUP HANDLER ---
cleanup() {
    local exit_code="${1:-$?}"
    trap - SIGINT SIGTERM EXIT

    if [[ "$SESSION_ACTIVE" == true ]]; then
        echo -e "\n- [SYSTEM HALT] Terminating processes..."
    fi

    # Stop active audio generator first
    if [[ -n "$GEN_PID" ]]; then
        kill "$GEN_PID" 2>/dev/null
        wait "$GEN_PID" 2>/dev/null
        GEN_PID=""
    fi

    # Close persistent FIFO descriptor so aplay/ffmpeg flushes and exits cleanly on EOF
    exec 3>&- 3<&- 2>/dev/null || true

    if [[ -n "$OUTPUT_PID" ]]; then
        local waited=0
        while kill -0 "$OUTPUT_PID" 2>/dev/null && [[ $waited -lt 20 ]]; do
            sleep 0.1
            waited=$((waited + 1))
        done
        if kill -0 "$OUTPUT_PID" 2>/dev/null; then
            kill "$OUTPUT_PID" 2>/dev/null
            sleep 0.2
            kill -9 "$OUTPUT_PID" 2>/dev/null
        fi
        wait "$OUTPUT_PID" 2>/dev/null
        OUTPUT_PID=""
    fi

    if [[ -n "$TMP_DIR" && -d "$TMP_DIR" ]]; then
        rm -rf "$TMP_DIR"
    fi

    if [[ "$SESSION_ACTIVE" == true ]]; then
        echo "- Acid_Audio session closed."
    fi
    exit "$exit_code"
}
trap 'cleanup 130' SIGINT
trap 'cleanup 143' SIGTERM
trap 'cleanup' EXIT

# --- AUDIO PIPELINE INITIALIZATION ---
TMP_DIR=$(mktemp -d -p . vlx_tmp.XXXXXXXXXX) || {
    echo "Error: Failed to create temporary directory." >&2
    exit 1
}
COMPILED_BINARY="$TMP_DIR/vlx_bin"
AUDIO_FIFO="$TMP_DIR/audio.fifo"
mkfifo "$AUDIO_FIFO" || {
    echo "Error: Failed to create audio FIFO." >&2
    exit 1
}

# Keep FIFO open on FD 3 so output consumer never sees EOF during generator swaps;
# close FD 3 in the consumer itself so it receives EOF cleanly when cleanup closes FD 3.
exec 3<>"$AUDIO_FIFO"
"${OUTPUT_CMD[@]}" < "$AUDIO_FIFO" 3>&- 2>/dev/null &
OUTPUT_PID=$!
SESSION_ACTIVE=true

# --- CORE LOGIC ---

generate_chunk() {
    # Generates random bitwise rhythm pattern with variable complexity
    local complexity=$(( (RANDOM % 4) + 1 )) # 1 to 4 components
    local formula=""
    local i sub p1 p2 op

    for ((i = 0; i < complexity; i++)); do
        sub=""
        case $(( RANDOM % 8 )) in
            0)
                # Original style: t*(t>>p1|t>>p2)
                p1=$(( (RANDOM % 12) + 4 ))
                p2=$(( (RANDOM % 22) + 8 ))
                sub="t*(t>>$p1|t>>$p2)"
                ;;
            1)
                # Simple shift: t>>p1
                p1=$(( (RANDOM % 16) + 1 ))
                sub="t>>$p1"
                ;;
            2)
                # Multiplied shift: (t*p1)>>p2
                p1=$(( (RANDOM % 8) + 2 ))
                p2=$(( (RANDOM % 16) + 1 ))
                sub="(t*$p1)>>$p2"
                ;;
            3)
                # XOR rhythm: t^t>>p1
                p1=$(( (RANDOM % 12) + 4 ))
                sub="(t^t>>$p1)"
                ;;
            4)
                # Modulo rhythm: t%p1
                p1=$(( (RANDOM % 128) + 32 ))
                sub="(t%$p1)"
                ;;
            5)
                # Polyrhythm: (t>>p1)|(t>>p2)
                p1=$(( (RANDOM % 8) + 1 ))
                p2=$(( (RANDOM % 16) + 8 ))
                sub="(t>>$p1)|(t>>$p2)"
                ;;
            6)
                # Masked multiplication: (t*p1)&(t>>p2)
                p1=$(( (RANDOM % 8) + 2 ))
                p2=$(( (RANDOM % 8) + 1 ))
                sub="(t*$p1)&(t>>$p2)"
                ;;
            7)
                # Interference: (t>>p1)^(t>>p2)
                p1=$(( (RANDOM % 8) + 2 ))
                p2=$(( (RANDOM % 16) + 8 ))
                sub="(t>>$p1)^(t>>$p2)"
                ;;
        esac

        if [[ -z "$formula" ]]; then
            formula="$sub"
        else
            case $(( RANDOM % 3 )) in
                0) op="|" ;;
                1) op="^" ;;
                2) op="+" ;;
            esac
            formula="($formula)$op($sub)"
        fi
    done

    local mask=$(( (RANDOM % 128) + 16 ))
    echo "($formula)&$mask"
}

get_random_op() {
    echo "${OPS[$RANDOM % ${#OPS[@]}]}"
}

rebuild_and_play() {
    local new_formula=""
    local i raw_layer clean_layer

    echo -e "\n- TRACKLIST ($MODE_NAME):"
    echo "------------------------------------------------"

    for i in "${!LAYERS[@]}"; do
        raw_layer="${LAYERS[$i]}"

        # SMART MIXING: Strip leading operator if layer is at index 0
        if [[ "$i" -eq 0 ]]; then
            case "$raw_layer" in
                [\|\^\+]*)
                    clean_layer="${raw_layer#[\|\^\+]}"
                    clean_layer="${clean_layer#"${clean_layer%%[![:space:]]*}"}"
                    ;;
                *)
                    clean_layer="$raw_layer"
                    ;;
            esac
            new_formula="$clean_layer"
            echo "   [$i] $clean_layer (Lead)"
        else
            new_formula="($new_formula) $raw_layer"
            echo "   [$i] $raw_layer"
        fi
    done
    echo "------------------------------------------------"

    # C Source Construction (exact 8000 Hz real-time pacing in 32 ms chunks)
    local source_code
    source_code="#define _POSIX_C_SOURCE 200809L
#include <stdint.h>
#include <time.h>
#include <unistd.h>
int main(void) {
    unsigned int t = 0;
    unsigned char buf[256];
    struct timespec next;
    clock_gettime(CLOCK_MONOTONIC, &next);
    for (;;) {
        for (int i = 0; i < 256; i++, t++) {
            buf[i] = (unsigned char)($new_formula);
        }
        if (write(1, buf, sizeof(buf)) <= 0) break;
        next.tv_nsec += 32000000L;
        if (next.tv_nsec >= 1000000000L) {
            next.tv_sec += 1;
            next.tv_nsec -= 1000000000L;
        }
        clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &next, NULL);
    }
    return 0;
}"

    # Compile to staging binary first for seamless hot-swap
    local staging_binary="${COMPILED_BINARY}_next"
    if ! printf "%s" "$source_code" | gcc -x c - -o "$staging_binary" -w; then
        echo "Error: Compilation failed. Previous audio layer kept running." >&2
        return 1
    fi

    FULL_FORMULA="$new_formula"

    # Swap only the generator process; output consumer (aplay/ffmpeg) stays alive
    if [[ -n "$GEN_PID" ]]; then
        kill "$GEN_PID" 2>/dev/null
        wait "$GEN_PID" 2>/dev/null
    fi

    mv "$staging_binary" "$COMPILED_BINARY"
    "$COMPILED_BINARY" >&3 2>/dev/null &
    GEN_PID=$!

    if ! kill -0 "$OUTPUT_PID" 2>/dev/null; then
        echo "Warning: Audio output process ($MODE_NAME) has exited unexpectedly." >&2
    fi

    return 0
}

# --- UI INITIALIZATION ---
if [[ -t 1 ]]; then
    clear
fi
echo "=================================================="
echo "   Acid_Audio v1.0 // 8-Bit Bytebeat Sequencer    "
echo "=================================================="
echo "COMMANDS:"
echo " [ENTER]      : Add Random Layer"
echo " a <formula>  : Add Manual Layer (e.g. 'a t>>4')"
echo " d <id>       : Delete Layer (e.g. 'd 0')"
echo " s            : Save Formula to Disk"
echo " r            : Reset All"
echo " q            : Quit"
echo "--------------------------------------------------"

if [[ -n "$MANUAL_FORMULA" ]]; then
    echo "- Manual Input Detected."
    LAYERS+=("$MANUAL_FORMULA")
else
    BASE_CHUNK=$(generate_chunk)
    LAYERS+=("$BASE_CHUNK & t>>8")
fi

rebuild_and_play

# --- MAIN EVENT LOOP ---
while read -r -p "Acid> " INPUT_STR; do
    INPUT_TRIMMED="${INPUT_STR#"${INPUT_STR%%[![:space:]]*}"}"
    read -r cmd arg <<< "$INPUT_TRIMMED"

    # Preserve full formula (including spaces) for manual add command
    if [[ "$cmd" == "a" ]]; then
        arg="${INPUT_TRIMMED#a}"
        arg="${arg#"${arg%%[![:space:]]*}"}"
    fi

    case "$cmd" in
        q|quit|exit)
            cleanup 0
            ;;

        r)
            echo "- System Reset."
            LAYERS=()
            BASE_CHUNK=$(generate_chunk)
            LAYERS+=("$BASE_CHUNK & t>>8")
            rebuild_and_play
            ;;

        d)
            if [[ ! "$arg" =~ ^[0-9]+$ || "$arg" -ge "${#LAYERS[@]}" ]]; then
                echo "Error: Invalid layer ID '$arg'." >&2
            elif [[ "${#LAYERS[@]}" -le 1 ]]; then
                echo "Error: Cannot delete the last remaining layer. Use 'r' to reset." >&2
            else
                unset 'LAYERS[$arg]'
                LAYERS=("${LAYERS[@]}")
                rebuild_and_play
            fi
            ;;

        s)
            {
                echo "--- $(date) ---"
                echo "$FULL_FORMULA"
            } >> "$FILE_OUTPUT"
            echo "- Configuration saved to $FILE_OUTPUT"
            ;;

        a)
            if [[ -n "$arg" ]]; then
                if validate_formula "$arg"; then
                    OP=$(get_random_op)
                    LAYERS+=("$OP ($arg)")
                    if ! rebuild_and_play; then
                        unset 'LAYERS[${#LAYERS[@]}-1]'
                    fi
                fi
            else
                echo "Usage: a <formula>" >&2
            fi
            ;;

        "")
            OP=$(get_random_op)
            CHUNK=$(generate_chunk)
            SHIFT=$(( (RANDOM % 5) + 6 ))
            LAYERS+=("$OP ($CHUNK & t>>$SHIFT)")
            rebuild_and_play
            ;;

        *)
            echo "Unknown command: '$cmd'. Use [ENTER], a, d, s, r, or q." >&2
            ;;
    esac
done

cleanup 0
