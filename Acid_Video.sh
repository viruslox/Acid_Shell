#!/bin/bash

# ==============================================================================
#  Acid_Shell v1.0
#  Procedural Video Generator / Streamer
#  Concept by VirusLox | Code by Gemini
# ==============================================================================

show_help() {
    echo "=============================================================================="
    echo "     _         _    _   ___ _        _ _ "
    echo "    /_\  _ __ (_)__| | / __| |_  ___| | |"
    echo "   / _ \|/ _| |/ _\` | \__ \ ' \/ -_) | |"
    echo "  /_/ \_\__|_|_\__,_| |___/_||_\___|_|_|"
    echo ""
    echo "  Acid_Shell v1.0"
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
    echo "  -s <WxH>        Resolution (e.g., 1280x720)"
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
    echo "                  If [file] is omitted, saves as 'AcidVideo_<type>_<date>_<time>.webm'."
    echo ""
    echo "Modifiers (combineable):"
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
    echo "  help, --help         Display this help message."
    echo ""
    echo "Note: -stream and -save are mutually exclusive."
    exit 0
}

validate_endpoint() {
    local regex='^[a-zA-Z0-9.:/@?&=_-]+$'
    if [[ ! "$1" =~ $regex ]]; then
        echo "Error: Invalid endpoint format."
        exit 1
    fi
    if [[ "$1" == -* ]]; then
        echo "Error: Endpoint cannot start with a hyphen."
        exit 1
    fi
}

validate_filename() {
    if [[ ! "$1" =~ ^[a-zA-Z0-9._-]+$ ]]; then
        echo "Error: Invalid characters in filename. Allowed: a-z A-Z 0-9 . _ -"
        exit 1
    fi
    if [[ "$1" == -* ]]; then
        echo "Error: Filename cannot start with a hyphen."
        exit 1
    fi
}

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

# --- TOP-LEVEL COMMANDS ---
if [[ "$1" == "help" || "$1" == "--help" || "$1" == "-h" ]]; then
    show_help

elif [[ "$1" == "update" || "$1" == "--update" ]]; then
    echo "- Updating script from GitHub..."
    UPDATE_URL="https://raw.githubusercontent.com/viruslox/Acid_Shell/main/Acid_Video.sh"
    TEMP_FILE=$(mktemp -p . acid_update_tmp.XXXXXXXXXX) || { echo "Error: Failed to create temporary file."; exit 1; }

    if command -v curl &> /dev/null; then
        curl -fsL "$UPDATE_URL" -o "$TEMP_FILE"
    elif command -v wget &> /dev/null; then
        wget -q "$UPDATE_URL" -O "$TEMP_FILE"
    else
        echo "Error: Neither 'curl' nor 'wget' found. Cannot update."
        rm -f "$TEMP_FILE"
        exit 1
    fi

    if [ $? -eq 0 ] && [ -s "$TEMP_FILE" ]; then
        chmod +x "$TEMP_FILE"
        mv "$TEMP_FILE" "$0"
        if [ $? -eq 0 ]; then
            echo "- Update successful. Please restart the script."
            exit 0
        else
            echo "Error: Failed to replace the script (permission denied?)."
            rm -f "$TEMP_FILE"
            exit 1
        fi
    else
        echo "Error: Update failed or downloaded file is empty."
        rm -f "$TEMP_FILE"
        exit 1
    fi
fi

# --- CLEANUP HANDLER ---
cleanup() {
    trap - SIGINT SIGTERM
    echo -e "\n- [SYSTEM HALT] Stopping generator..."
    exit 130
}
trap cleanup SIGINT SIGTERM

# --- SYSTEM CHECKS ---
if ! command -v ffmpeg &> /dev/null; then echo "Error: 'ffmpeg' not found."; exit 1; fi

# --- ARGUMENT PARSING ---
while [[ "$#" -gt 0 ]]; do
    case $1 in
        -t) TYPE="$2"; shift ;;
        -s) SIZE="$2"; shift ;;
        -f) FPS="$2"; shift ;;
        -d) DUR="$2"; shift ;;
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
                echo "Error: -stream requires a URL argument."
                exit 1
            fi
            ;;
        -save)
            SAVE=true
            # Check if next argument exists and is not a flag
            if [[ "$#" -gt 1 && "$2" != -* ]]; then
                SAVE_NAME="$2"
                validate_filename "$SAVE_NAME"
                shift
            fi
            ;;
        *) echo "Error: Unknown option $1"; show_help ;;
    esac
    shift
done

# --- VALIDATION ---
if [[ -z "$TYPE" || -z "$SIZE" || -z "$FPS" ]]; then show_help; fi
if [[ "$STREAM" == false && "$SAVE" == false ]]; then show_help; fi
if [[ "$STREAM" == true && "$SAVE" == true ]]; then
    echo "Error: -stream and -save cannot be used together."
    show_help
fi

if [[ ! "$SIZE" =~ ^[0-9]+x[0-9]+$ ]] || [ "$FPS" -lt 1 ] || [ "$FPS" -gt 60 ]; then
    echo "Error: Invalid dimensions or FPS out of range (1-60)."
    exit 1
fi

W=$(echo $SIZE | cut -d'x' -f1)
H=$(echo $SIZE | cut -d'x' -f2)

# --- OUTPUT CONFIGURATION ---
if [ "$SAVE" = true ]; then
    if [ -z "$SAVE_NAME" ]; then
        SAVE_NAME="AcidVideo_${TYPE}_$(date +%Y-%m-%d_%H-%M-%S).webm"
    fi
    OUTPUT="$SAVE_NAME"
fi

if [ "$STREAM" = true ]; then
    OUTPUT="$STREAM_URL"
fi

# --- GENERATOR DEFINITIONS ---
case $TYPE in
    urandom)
        # Raw entropy stream
        INPUT="-f lavfi -i nullsrc=s=$SIZE:r=$FPS,format=rgba,noise=all_strength=100:allf=t+u"
        ;;
    fourier)
        # Tri-channel interference patterns
        INPUT="-f lavfi -i nullsrc=s=$SIZE:r=$FPS,format=gray8 -f lavfi -i nullsrc=s=${W}x1:r=$FPS,format=gray8 -f lavfi -i nullsrc=s=1x${H}:r=$FPS,format=gray8 -filter_complex [1:v]geq=lum='128+127*sin(X/30+T)',scale=${W}x${H}:flags=neighbor,setsar=1[g];[2:v]geq=lum='128+127*cos(Y/30+T)',scale=${W}x${H}:flags=neighbor,setsar=1[b];[0:v]geq=lum='128+127*sin(hypot(X-W/2,Y-H/2)/20-T)'[r];[g][b][r]mergeplanes=map0s=0:map0p=0:map1s=1:map1p=0:map2s=2:map2p=0:format=gbrp[out] -map [out]"
        ;;
    fibonacci)
        # Golden ratio spiral-based math
        INPUT="-f lavfi -i nullsrc=s=$SIZE:r=$FPS -vf geq=r='128+120*sin(sqrt(X*X+Y*Y)*1.618-T)':g='128+120*sin(X*1.618+T)':b='128+120*sin(Y*1.618+T)'"
        ;;
    fractal)
        INPUT="-f lavfi -i mandelbrot=size=$SIZE:rate=$FPS"
        ;;
    seq)
        INPUT="-f lavfi -i testsrc=size=$SIZE:rate=$FPS"
        ;;
    perlin)
        # Organic Clouds/Smoke
        INPUT="-f lavfi -i nullsrc=s=$SIZE:r=$FPS,format=yuva420p -vf noise=alls=100:allf=t+u,scale=w=iw/10:h=ih/10:flags=neighbor,scale=w=$W:h=$H:flags=bicubic,gblur=sigma=10"
        ;;
    reaction)
        # Reaction-Diffusion (Stripes/Mazes)
        INPUT="-f lavfi -i nullsrc=s=$SIZE:r=$FPS,format=gray8 -filter_complex noise=alls=100:allf=t+u[n];[n]split[a][b];[a]gblur=sigma=2[a1];[b]gblur=sigma=5[b1];[a1][b1]blend=all_mode=difference,geq=lum='gt(p(X,Y),10)*255'[out] -map [out]"
        ;;
    voronoi)
        # Voronoi Cellular/Mosaic
        INPUT="-f lavfi -i nullsrc=s=$SIZE:r=$FPS,format=gray8 -vf geq=lum='min(hypot(X-W*0.2-W*0.1*sin(T),Y-H*0.2-H*0.1*cos(T)),min(hypot(X-W*0.8+W*0.1*sin(T*1.1),Y-H*0.8+H*0.1*cos(T*1.1)),hypot(X-W*0.5,Y-H*0.5+H*0.3*sin(T*0.7))))',geq=lum='255-lum(X,Y)/W*255*4'"
        ;;
    chaos)
        # Lorenz/Chaos Orbits
        INPUT="-f lavfi -i aevalsrc=exprs='sin(10*t+sin(t))|cos(11*t+cos(t))':s=44100 -filter_complex [0:a]avectorscope=s=$SIZE:r=$FPS:zoom=2:rc=0:gc=255:bc=0:rf=0:gf=0:bf=0[out] -map [out]"
        ;;
    life)
        # Game of Life
        INPUT="-f lavfi -i life=s=$SIZE:r=$FPS:mold=10:life_color=0x00FF00:death_color=0x000000"
        ;;
    *) echo "Unknown generator type."; show_help ;;
esac

# --- MODIFIER CHAIN ---
MOD_CHAIN=""
if [ "$ZOOM" = true ]; then MOD_CHAIN+="zoompan=z='min(zoom+0.0015,1.5)':d=1:s=${W}x${H},"; fi
if [ "$HUE" = true ]; then MOD_CHAIN+="hue=h=t*10,"; fi
if [ "$TINT" = true ]; then MOD_CHAIN+="colorbalance=rs=.1:gs=-.1:bs=.1,"; fi
if [ "$EDGE" = true ]; then MOD_CHAIN+="edgedetect=low=0.1:high=0.4,"; fi
if [ "$PIXELATE" = true ]; then MOD_CHAIN+="scale=w=iw/10:h=ih/10:flags=neighbor,scale=w=$W:h=$H:flags=neighbor,"; fi
if [ "$LUMA" = true ]; then MOD_CHAIN+="lumakey=threshold=0.05:tolerance=0.1:softness=0.2,"; fi
if [ "$LAGFUN" = true ]; then MOD_CHAIN+="lagfun=decay=0.95,"; fi
if [ "$VIGNETTE" = true ]; then MOD_CHAIN+="vignette,"; fi

# Remove trailing comma
MOD_CHAIN=${MOD_CHAIN%,}

# Apply Modifiers
if [ -n "$MOD_CHAIN" ]; then
    if [[ "$INPUT" == *"-filter_complex "* ]]; then
        if [[ "$INPUT" == *"[out] -map [out]"* ]]; then
            INPUT="${INPUT/\[out\] -map \[out\]/,$MOD_CHAIN[out] -map [out]}"
        else
            INPUT="${INPUT},$MOD_CHAIN"
        fi
    elif [[ "$INPUT" == *"-vf "* ]]; then
        INPUT="${INPUT},$MOD_CHAIN"
    else
        INPUT="$INPUT -vf $MOD_CHAIN"
    fi
fi

INPUT="${INPUT//-f lavfi/-re -f lavfi}"

# --- EXECUTION ---
echo "=================================================="
echo "   Acid_Shell v1.0 // Procedural Video Generator   "
echo "=================================================="
echo "- Type: $TYPE | Size: $SIZE | FPS: $FPS"
if [ -n "$MOD_CHAIN" ]; then echo "- Modifiers: $MOD_CHAIN"; fi
if [ "$SAVE" = true ]; then echo "- Mode: Save -> $OUTPUT"; fi
if [ "$STREAM" = true ]; then echo "- Mode: Stream -> $OUTPUT"; fi
echo "--------------------------------------------------"
echo "- Executing $TYPE engine..."

DUR_ARG=""
if [[ -n "$DUR" ]]; then
    DUR_ARG="-t $DUR"
else
    echo "- Running indefinitely. Press Ctrl-C to stop."
fi

if [ "$STREAM" = true ]; then
    # Detect format based on protocol
    FMT=""
    if [[ "$OUTPUT" == srt://* ]]; then
        FMT="-f mpegts"
    elif [[ "$OUTPUT" == rtsp://* ]]; then
        FMT="-f rtsp"
    elif [[ "$OUTPUT" == rtsps://* ]]; then
        FMT="-f rtsp"
    fi
    # Stream with low latency settings
    ffmpeg -y $INPUT $DUR_ARG -c:v libx264 -preset ultrafast -tune zerolatency -pix_fmt yuv420p $FMT "$OUTPUT"
else
    # Save to file (keep original settings)
    ffmpeg -y $INPUT $DUR_ARG -auto-alt-ref 0 -c:v libvpx -cpu-used 4 -deadline realtime -pix_fmt yuva420p "$OUTPUT"
    echo "- Video saved to $OUTPUT"
fi
