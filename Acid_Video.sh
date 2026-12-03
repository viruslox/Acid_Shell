#!/bin/bash

# ==============================================================================
#  Acid_Video v1.0
#  Procedural Video Generator / Streamer
#  Concept by VirusLox | Code by Gemini
# ==============================================================================

TYPE=""
SIZE=""
FPS=""
DUR=""
OUTPUT=""
SAVE=false
STREAM=false
SAVE_NAME=""
STREAM_URL=""
LUMA=false
HUE=false
TINT=false
VIGNETTE=false
ZOOM=false
LAGFUN=false
PIXELATE=false
EDGE=false
FFMPEG_PID=""

show_help() {
    local exit_code="${1:-0}"
    echo "=============================================================================="
    echo "     _         _    _   ___ _        _ _ "
    echo "    /_\  _ __ (_)__| | / __| |_  ___| | |"
    echo "   / _ \|/ _| |/ _\` | \__ \ ' \/ -_) | |"
    echo "  /_/ \_\__|_|_\__,_| |___/_||_\___|_|_|"
    echo ""
    echo "  Acid_Video v1.0"
    echo "  Procedural Video Generator / Streamer"
    echo "  Concept by VirusLox | Code by Gemini"
    echo "=============================================================================="
    echo ""
    echo "Usage: $0 -t <type> -s <WxH> -f <fps> [-d <sec>] [modifiers] [-stream <url> | -save [filename]]"
    echo ""
    echo "Required Arguments:"
    echo ""
    echo "  -t <type>       Generator type: urandom, seq, fibonacci, fourier, fractal,"
    echo "                  perlin, reaction, voronoi, chaos, life"
    echo "  -s <WxH>        Resolution (e.g., 1280x720; minimum 16x16)"
    echo "  -f <fps>        Frame rate (1-60)"
    echo ""
    echo "Optional Arguments:"
    echo ""
    echo "  -d <sec>        Duration in seconds. If omitted, runs until Ctrl-C."
    echo ""
    echo "  -stream <url>   Stream video via SRT/RTSP/RTSPS protocol."
    echo "                  Example: $0 -t life -s 1280x720 -f 30 -stream rtsp://127.0.0.1:8554/live"
    echo ""
    echo "  -save [file]    Save video to a file."
    echo "                  If [file] is omitted, saves as 'Acid_Video_<type>_<date>_<time>.webm'."
    echo ""
    echo "Modifiers (combinable):"
    echo "  -luma           Enable Luma Keying (transparency based on brightness)"
    echo "  -hue            Enable Dynamic Hue Shift"
    echo "  -tint           Enable Color Tint"
    echo "  -vignette       Enable Vignette"
    echo "  -zoom           Enable Dynamic Zoom"
    echo "  -lagfun         Enable Lagfun (trails/decay)"
    echo "  -pixelate       Enable Pixelation (Mosaic)"
    echo "  -edge           Enable Edge Detection"
    echo ""
    echo "  update, --update     Update the script from the official GitHub repository."
    echo "  help, --help, -h     Display this help message."
    echo ""
    echo "Note: -stream and -save are mutually exclusive."
    exit "$exit_code"
}

self_update() {
    local update_url="https://raw.githubusercontent.com/viruslox/Acid_Shell/main/Acid_Video.sh"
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

# --- TOP-LEVEL COMMANDS ---
if [[ "${1:-}" == "help" || "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    show_help 0
elif [[ "${1:-}" == "update" || "${1:-}" == "--update" ]]; then
    self_update
fi

# --- CLEANUP HANDLER ---
cleanup() {
    local exit_code="${1:-130}"
    trap - SIGINT SIGTERM
    echo -e "\n- [SYSTEM HALT] Stopping generator..."
    if [[ -n "$FFMPEG_PID" ]] && kill -0 "$FFMPEG_PID" 2>/dev/null; then
        kill -INT "$FFMPEG_PID" 2>/dev/null
        wait "$FFMPEG_PID" 2>/dev/null
    fi
    exit "$exit_code"
}
trap 'cleanup 130' SIGINT
trap 'cleanup 143' SIGTERM

# --- SYSTEM CHECKS ---
if ! command -v ffmpeg &> /dev/null; then
    echo "Error: 'ffmpeg' not found." >&2
    exit 1
fi

# --- ARGUMENT PARSING ---
while [[ "$#" -gt 0 ]]; do
    case "$1" in
        help|--help|-h)
            show_help 0
            ;;
        -t)
            if [[ "$#" -lt 2 || "$2" == -* ]]; then
                echo "Error: -t requires a generator type." >&2
                exit 1
            fi
            TYPE="$2"
            shift
            ;;
        -s)
            if [[ "$#" -lt 2 || "$2" == -* ]]; then
                echo "Error: -s requires a resolution (e.g., 1280x720)." >&2
                exit 1
            fi
            SIZE="$2"
            shift
            ;;
        -f)
            if [[ "$#" -lt 2 || "$2" == -* ]]; then
                echo "Error: -f requires a frame rate (1-60)." >&2
                exit 1
            fi
            FPS="$2"
            shift
            ;;
        -d)
            if [[ "$#" -lt 2 || "$2" == -* ]]; then
                echo "Error: -d requires a duration in seconds." >&2
                exit 1
            fi
            DUR="$2"
            shift
            ;;
        -luma) LUMA=true ;;
        -hue) HUE=true ;;
        -tint) TINT=true ;;
        -vignette) VIGNETTE=true ;;
        -zoom) ZOOM=true ;;
        -lagfun) LAGFUN=true ;;
        -pixelate) PIXELATE=true ;;
        -edge) EDGE=true ;;
        -stream)
            STREAM=true
            if [[ "$#" -gt 1 && "$2" != -* ]]; then
                STREAM_URL="$2"
                validate_endpoint "$STREAM_URL"
                shift
            else
                echo "Error: -stream requires a URL argument." >&2
                exit 1
            fi
            ;;
        -save)
            SAVE=true
            if [[ "$#" -gt 1 && "$2" != -* ]]; then
                SAVE_NAME="$2"
                validate_filename "$SAVE_NAME"
                shift
            fi
            ;;
        *)
            echo "Error: Unknown option $1" >&2
            show_help 1
            ;;
    esac
    shift
done

# --- VALIDATION ---
if [[ -z "$TYPE" || -z "$SIZE" || -z "$FPS" ]]; then
    echo "Error: Missing required arguments (-t, -s, -f)." >&2
    show_help 1
fi

if [[ "$STREAM" == false && "$SAVE" == false ]]; then
    echo "Error: Either -stream or -save must be specified." >&2
    show_help 1
fi

if [[ "$STREAM" == true && "$SAVE" == true ]]; then
    echo "Error: -stream and -save cannot be used together." >&2
    show_help 1
fi

if [[ ! "$SIZE" =~ ^[0-9]+x[0-9]+$ ]]; then
    echo "Error: Invalid resolution format '$SIZE'. Expected WxH (e.g., 1280x720)." >&2
    exit 1
fi

W="${SIZE%x*}"
H="${SIZE#*x}"
if (( W < 16 || H < 16 )); then
    echo "Error: Resolution must be at least 16x16." >&2
    exit 1
fi

if [[ ! "$FPS" =~ ^[0-9]+$ ]] || (( FPS < 1 || FPS > 60 )); then
    echo "Error: FPS must be an integer between 1 and 60." >&2
    exit 1
fi

if [[ -n "$DUR" ]]; then
    if [[ ! "$DUR" =~ ^[0-9]+(\.[0-9]+)?$ || "$DUR" =~ ^0+(\.0+)?$ ]]; then
        echo "Error: Duration must be a positive number." >&2
        exit 1
    fi
fi

# --- OUTPUT CONFIGURATION ---
if [[ "$SAVE" == true ]]; then
    if [[ -z "$SAVE_NAME" ]]; then
        SAVE_NAME="Acid_Video_${TYPE}_$(date +%Y-%m-%d_%H-%M-%S).webm"
    elif [[ "$SAVE_NAME" != *.* ]]; then
        SAVE_NAME="${SAVE_NAME}.webm"
    fi
    OUTPUT="$SAVE_NAME"
fi

if [[ "$STREAM" == true ]]; then
    if [[ "$STREAM_URL" != *://* ]]; then
        echo "Error: Stream URL must include a protocol scheme (e.g., rtsp://, rtsps://, srt://)." >&2
        exit 1
    fi
    OUTPUT="$STREAM_URL"
fi

# Use real-time pacing (-re) only for live streaming or open-ended recording
declare -a RATE_ARGS=()
if [[ "$STREAM" == true || -z "$DUR" ]]; then
    RATE_ARGS=(-re)
fi

# --- GENERATOR DEFINITIONS ---
declare -a INPUT_ARGS=()
FILTER_TYPE="none"
FILTER_GRAPH=""

case "$TYPE" in
    urandom)
        # Raw entropy stream
        INPUT_ARGS=("${RATE_ARGS[@]}" -f lavfi -i "nullsrc=s=${SIZE}:r=${FPS},format=rgba,noise=all_strength=100:allf=t+u")
        ;;
    fourier)
        # Tri-channel interference patterns
        INPUT_ARGS=(
            "${RATE_ARGS[@]}" -f lavfi -i "nullsrc=s=${SIZE}:r=${FPS},format=gray8"
            "${RATE_ARGS[@]}" -f lavfi -i "nullsrc=s=${W}x1:r=${FPS},format=gray8"
            "${RATE_ARGS[@]}" -f lavfi -i "nullsrc=s=1x${H}:r=${FPS},format=gray8"
        )
        FILTER_TYPE="filter_complex"
        FILTER_GRAPH="[1:v]geq=lum='128+127*sin(X/30+T)',scale=${W}x${H}:flags=neighbor,setsar=1[g];[2:v]geq=lum='128+127*cos(Y/30+T)',scale=${W}x${H}:flags=neighbor,setsar=1[b];[0:v]geq=lum='128+127*sin(hypot(X-W/2,Y-H/2)/20-T)'[r];[g][b][r]mergeplanes=map0s=0:map0p=0:map1s=1:map1p=0:map2s=2:map2p=0:format=gbrp"
        ;;
    fibonacci)
        # Golden ratio spiral-based math
        INPUT_ARGS=("${RATE_ARGS[@]}" -f lavfi -i "nullsrc=s=${SIZE}:r=${FPS}")
        FILTER_TYPE="vf"
        FILTER_GRAPH="geq=r='128+120*sin(sqrt(X*X+Y*Y)*1.618-T)':g='128+120*sin(X*1.618+T)':b='128+120*sin(Y*1.618+T)'"
        ;;
    fractal)
        INPUT_ARGS=("${RATE_ARGS[@]}" -f lavfi -i "mandelbrot=size=${SIZE}:rate=${FPS}")
        ;;
    seq)
        INPUT_ARGS=("${RATE_ARGS[@]}" -f lavfi -i "testsrc=size=${SIZE}:rate=${FPS}")
        ;;
    perlin)
        # Organic Clouds/Smoke
        INPUT_ARGS=("${RATE_ARGS[@]}" -f lavfi -i "nullsrc=s=${SIZE}:r=${FPS},format=yuva420p")
        FILTER_TYPE="vf"
        FILTER_GRAPH="noise=alls=100:allf=t+u,scale=w=iw/10:h=ih/10:flags=neighbor,scale=w=${W}:h=${H}:flags=bicubic,gblur=sigma=10"
        ;;
    reaction)
        # Reaction-Diffusion (Stripes/Mazes)
        INPUT_ARGS=("${RATE_ARGS[@]}" -f lavfi -i "nullsrc=s=${SIZE}:r=${FPS},format=gray8")
        FILTER_TYPE="filter_complex"
        FILTER_GRAPH="noise=alls=100:allf=t+u[n];[n]split[a][b];[a]gblur=sigma=2[a1];[b]gblur=sigma=5[b1];[a1][b1]blend=all_mode=difference,geq=lum='gt(p(X,Y),10)*255'"
        ;;
    voronoi)
        # Voronoi Cellular/Mosaic
        INPUT_ARGS=("${RATE_ARGS[@]}" -f lavfi -i "nullsrc=s=${SIZE}:r=${FPS},format=gray8")
        FILTER_TYPE="vf"
        FILTER_GRAPH="geq=lum='min(hypot(X-W*0.2-W*0.1*sin(T),Y-H*0.2-H*0.1*cos(T)),min(hypot(X-W*0.8+W*0.1*sin(T*1.1),Y-H*0.8+H*0.1*cos(T*1.1)),hypot(X-W*0.5,Y-H*0.5+H*0.3*sin(T*0.7))))',geq=lum='255-lum(X,Y)/W*255*4'"
        ;;
    chaos)
        # Lissajous/Chaos Orbits
        INPUT_ARGS=("${RATE_ARGS[@]}" -f lavfi -i "aevalsrc=exprs='sin(10*t+sin(t))|cos(11*t+cos(t))':s=44100")
        FILTER_TYPE="filter_complex"
        FILTER_GRAPH="[0:a]avectorscope=s=${SIZE}:r=${FPS}:zoom=2:rc=0:gc=255:bc=0:rf=0:gf=0:bf=0"
        ;;
    life)
        # Game of Life
        INPUT_ARGS=("${RATE_ARGS[@]}" -f lavfi -i "life=s=${SIZE}:r=${FPS}:mold=10:life_color=0x00FF00:death_color=0x000000")
        ;;
    *)
        echo "Error: Unknown generator type '$TYPE'." >&2
        show_help 1
        ;;
esac

# --- MODIFIER CHAIN ---
MOD_CHAIN=""
if [[ "$ZOOM" == true ]]; then MOD_CHAIN+="zoompan=z='min(zoom+0.0015,1.5)':d=1:s=${W}x${H}:fps=${FPS},"; fi
if [[ "$HUE" == true ]]; then MOD_CHAIN+="hue=h=t*10,"; fi
if [[ "$TINT" == true ]]; then MOD_CHAIN+="colorbalance=rs=.1:gs=-.1:bs=.1,"; fi
if [[ "$EDGE" == true ]]; then MOD_CHAIN+="edgedetect=low=0.1:high=0.4,"; fi
if [[ "$PIXELATE" == true ]]; then MOD_CHAIN+="scale=w=iw/10:h=ih/10:flags=neighbor,scale=w=${W}:h=${H}:flags=neighbor,"; fi
if [[ "$LUMA" == true ]]; then MOD_CHAIN+="lumakey=threshold=0.05:tolerance=0.1:softness=0.2,"; fi
if [[ "$LAGFUN" == true ]]; then MOD_CHAIN+="lagfun=decay=0.95,"; fi
if [[ "$VIGNETTE" == true ]]; then MOD_CHAIN+="vignette,"; fi

# Remove trailing comma
MOD_CHAIN="${MOD_CHAIN%,}"

# Build filter arguments safely as an array
declare -a FILTER_ARGS=()
if [[ "$FILTER_TYPE" == "filter_complex" ]]; then
    if [[ -n "$MOD_CHAIN" ]]; then
        FILTER_ARGS=(-filter_complex "${FILTER_GRAPH},${MOD_CHAIN}[out]" -map "[out]")
    else
        FILTER_ARGS=(-filter_complex "${FILTER_GRAPH}[out]" -map "[out]")
    fi
elif [[ "$FILTER_TYPE" == "vf" ]]; then
    if [[ -n "$MOD_CHAIN" ]]; then
        FILTER_ARGS=(-vf "${FILTER_GRAPH},${MOD_CHAIN}")
    else
        FILTER_ARGS=(-vf "${FILTER_GRAPH}")
    fi
elif [[ -n "$MOD_CHAIN" ]]; then
    FILTER_ARGS=(-vf "${MOD_CHAIN}")
fi

# --- EXECUTION ---
echo "=================================================="
echo "   Acid_Video v1.0 // Procedural Video Generator  "
echo "=================================================="
echo "- Type: $TYPE | Size: $SIZE | FPS: $FPS"
if [[ -n "$MOD_CHAIN" ]]; then echo "- Modifiers: $MOD_CHAIN"; fi
if [[ "$SAVE" == true ]]; then echo "- Mode: Save -> $OUTPUT"; fi
if [[ "$STREAM" == true ]]; then
    echo "- Mode: Stream -> $OUTPUT"
    if [[ "$LUMA" == true ]]; then
        echo "- Note: -luma alpha transparency is flattened in H.264 streaming mode (yuv420p)."
    fi
fi
echo "--------------------------------------------------"
echo "- Executing $TYPE engine..."

declare -a DUR_ARGS=()
if [[ -n "$DUR" ]]; then
    DUR_ARGS=(-t "$DUR")
else
    echo "- Running indefinitely. Press Ctrl-C to stop."
fi

declare -a OUTPUT_ARGS=()
if [[ "$STREAM" == true ]]; then
    if [[ "$OUTPUT" == srt://* ]]; then
        OUTPUT_ARGS+=(-f mpegts)
    elif [[ "$OUTPUT" == rtsp://* || "$OUTPUT" == rtsps://* ]]; then
        OUTPUT_ARGS+=(-f rtsp)
    fi
    # Stream with low-latency H.264 settings
    ffmpeg -y "${INPUT_ARGS[@]}" "${FILTER_ARGS[@]}" "${DUR_ARGS[@]}" \
        -c:v libx264 -preset ultrafast -tune zerolatency -pix_fmt yuv420p \
        "${OUTPUT_ARGS[@]}" "$OUTPUT" &
    FFMPEG_PID=$!
    wait "$FFMPEG_PID"
    FFMPEG_STATUS=$?
    if [[ $FFMPEG_STATUS -ne 0 ]]; then
        echo "Error: FFmpeg streaming failed (exit code $FFMPEG_STATUS)." >&2
        exit "$FFMPEG_STATUS"
    fi
else
    # Save to file (VP8 with alpha support for WebM)
    ffmpeg -y "${INPUT_ARGS[@]}" "${FILTER_ARGS[@]}" "${DUR_ARGS[@]}" \
        -auto-alt-ref 0 -c:v libvpx -cpu-used 4 -deadline realtime -pix_fmt yuva420p \
        "$OUTPUT" &
    FFMPEG_PID=$!
    wait "$FFMPEG_PID"
    FFMPEG_STATUS=$?
    if [[ $FFMPEG_STATUS -eq 0 ]]; then
        echo "- Video saved to $OUTPUT"
    else
        echo "Error: FFmpeg encoding failed (exit code $FFMPEG_STATUS)." >&2
        exit "$FFMPEG_STATUS"
    fi
fi
