#!/bin/sh
# KOBrowser for Kindle and Kobo: Chromium's content_shell drawing straight
# into the framebuffer (--ozone-platform=fbdev).
#
#   run.sh run [url]     start the browser and wait until it exits
#                        (KO_PID=<pid>: freeze that process meanwhile, used by
#                        the KOReader plugin once KOReader has let go of input)
#   run.sh launch [url]  same, but first take the screen from the system UI
#                        (Nickel on Kobo, the framework on Kindle; both are
#                        paused, not restarted) and give it back afterwards:
#                        used by NickelMenu, KUAL and the Kindle launcher
#   run.sh stop          ask a running browser to exit
#   run.sh status
#
# Touch quirks: FBDEV_TOUCH_SWAP_XY / FBDEV_TOUCH_MIRROR_X / FBDEV_TOUCH_MIRROR_Y
# (1 or 0; the KOReader plugin passes KOReader's own per-model values).
# Unset swap: auto (landscape touch panel under a portrait screen).
# Log: $TMP/kobrowser.log
set -u
DIR=$(cd "$(dirname "$0")" && pwd)
URL_DEFAULT=https://en.m.wikipedia.org/

if [ -e /etc/upstart ] && command -v lipc-get-prop >/dev/null 2>&1; then
    DEVICE=kindle TMP=/var/tmp
    KO_DIR=/mnt/us/koreader
    # /mnt/us (FUSE) can't lock files, which the profile's databases need;
    # /var/local is the internal ext4 partition.
    PROFILE_DEFAULT=/var/local/kobrowser
else
    DEVICE=kobo TMP=/tmp
    KO_DIR=/mnt/onboard/.adds/koreader
    PROFILE_DEFAULT=
fi
LOG=$TMP/kobrowser.log
NICKEL_HELPERS="sickel hindenburg fickel strickel fontickel adobehost foxitpdf iink fmon nanoclock.lua"
PIDFILE=$TMP/kobrowser.pid
PROFILE=${KOBROWSER_PROFILE:-${PROFILE_DEFAULT:-$DIR/profile}}

log() { echo "$(date +%T) run.sh: $*" >> "$LOG"; }

# Linux before 3.2 (e.g. Kindle Paperwhite 3: 3.0.35) needs a patched loader, a
# touchscreen shim and less memory use; see build/old-kernel/README.md.
# KOBROWSER_OLD_KERNEL=0/1 overrides the detection.
case $(uname -r) in 2.*|3.0.*|3.1.*|3.0-*|3.1-*) OLD_KERNEL=1 ;; *) OLD_KERNEL=0 ;; esac
OLD_KERNEL=${KOBROWSER_OLD_KERNEL:-$OLD_KERNEL}
[ -f "$DIR/old-kernel.sh" ] && [ -f "$DIR/lib/ld-linux-old-kernel.so.3" ] || OLD_KERNEL=0
[ "$OLD_KERNEL" = 1 ] && . "$DIR/old-kernel.sh"

browser_pid() { [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null && cat "$PIDFILE"; }

fonts_conf() {
    {
        echo '<?xml version="1.0"?><!DOCTYPE fontconfig SYSTEM "fonts.dtd"><fontconfig>'
        for d in "$DIR/share/fonts" "$KO_DIR/fonts" /mnt/us/fonts /mnt/onboard/fonts \
                 /usr/java/lib/fonts /usr/local/Trolltech/QtEmbedded-4.6.2-arm/lib/fonts; do
            [ -d "$d" ] && echo "<dir>$d</dir>"
        done
        # Generic families -> KOReader's fonts (no system fontconfig rules here,
        # so "sans-serif" would otherwise pick any font, often a serif one).
        for fam in "sans-serif:Noto Sans:FreeSans:Nimbus Sans L" \
                   "sans:Noto Sans:FreeSans" "Arial:Noto Sans:FreeSans" \
                   "Helvetica:Noto Sans:FreeSans" "system-ui:Noto Sans:FreeSans" \
                   "serif:Noto Serif:FreeSerif" "Times New Roman:Noto Serif:FreeSerif" \
                   "monospace:Droid Sans Mono:Nimbus Mono L"; do
            echo "$fam" | awk -F: '{ printf "<alias binding=\"strong\"><family>%s</family><prefer>", $1;
                for (i = 2; i <= NF; i++) printf "<family>%s</family>", $i;
                print "<family>Noto Sans CJK SC</family></prefer></alias>" }'
        done
        # No family at all (the browser's toolbar, the keyboard): sans-serif.
        echo '<match target="pattern"><test qual="all" name="family" compare="not_eq"><string>sans-serif</string></test><test qual="all" name="family" compare="not_eq"><string>serif</string></test><test qual="all" name="family" compare="not_eq"><string>monospace</string></test><edit name="family" mode="append_last"><string>sans-serif</string></edit></match>'
        echo "<cachedir>$TMP/kobrowser.fccache</cachedir></fontconfig>"
    } > "$TMP/kobrowser.fonts.conf"
}

# --- system UI handover for `launch` (no KOReader involved) ---------------
take_screen() {
    : > "$TMP/kobrowser.state"
    if [ "$DEVICE" = kindle ] && [ "$OLD_KERNEL" = 1 ]; then
        old_take_screen
    elif [ "$DEVICE" = kindle ]; then
        lipc-set-prop com.lab126.pillow disableEnablePillow disable 2>/dev/null && echo pillow >> "$TMP/kobrowser.state"
        killall -STOP awesome 2>/dev/null && echo awesome >> "$TMP/kobrowser.state"
    else
        # Freeze Nickel and its helpers (sickel is its watchdog) instead of
        # killing them: restarting Nickel takes ~10 s, waking it is instant.
        # The browser grabs the touchscreen, so frozen Nickel sees no taps;
        # Wi-Fi (wpa_supplicant, dhcpcd) keeps running. The screen is saved
        # and put back on exit, since Nickel won't redraw it by itself.
        if pidof nickel >/dev/null 2>&1; then
            cat /dev/fb0 > "$TMP/kobrowser.fb" 2>/dev/null
            for p in nickel $NICKEL_HELPERS; do
                for pid in $(pidof "$p"); do
                    kill -STOP "$pid" 2>/dev/null && echo "pid $pid" >> "$TMP/kobrowser.state"
                done
            done
            echo nickel >> "$TMP/kobrowser.state"
        fi
    fi
}

give_back_screen() {
    [ -f "$TMP/kobrowser.state" ] || return 0
    if grep -q gui "$TMP/kobrowser.state"; then
        old_give_back_screen
    elif [ "$DEVICE" = kindle ]; then
        grep -q awesome "$TMP/kobrowser.state" && killall -CONT awesome 2>/dev/null
        grep -q pillow "$TMP/kobrowser.state" && lipc-set-prop com.lab126.pillow disableEnablePillow enable 2>/dev/null
        DISPLAY=:0 xrefresh 2>/dev/null
    elif grep -q nickel "$TMP/kobrowser.state"; then
        if [ -s "$TMP/kobrowser.fb" ]; then
            cat "$TMP/kobrowser.fb" > /dev/fb0 2>/dev/null
            rm -f "$TMP/kobrowser.fb"
            [ -x "$KO_DIR/fbink" ] && "$KO_DIR/fbink" -q -f -s 2>/dev/null
        fi
        for pid in $(sed -n 's/^pid //p' "$TMP/kobrowser.state"); do
            kill -CONT "$pid" 2>/dev/null
        done
    fi
    rm -f "$TMP/kobrowser.state"
}

# --- the browser -------------------------------------------------------------
run_browser() {
    url=${1:-}
    # No URL: the home page from the browser's settings (menu > Browser settings).
    [ -n "$url" ] || url=$(cat "$PROFILE/kindle/home.txt" 2>/dev/null)
    [ -n "$url" ] || url=$URL_DEFAULT
    if browser_pid >/dev/null; then log "already running"; return 1; fi
    : > "$LOG"
    mkdir -p "$PROFILE" "$TMP/kobrowser-cache"
    fonts_conf
    [ "$DEVICE" = kobo ] && ifconfig lo 127.0.0.1 up 2>/dev/null   # DevTools, local IPC

    FBINK=$KO_DIR/fbink
    export FONTCONFIG_FILE=$TMP/kobrowser.fonts.conf FBDEV_GRAB_TOUCH=${FBDEV_GRAB_TOUCH-1}
    export FBDEV_EINK_LIB=${FBDEV_EINK_LIB:-$DIR/lib/libeink-$DEVICE.so}
    [ -x "$FBINK" ] && export FBDEV_REFRESH="$FBINK -q -s"   # fallback only
    [ -x "$FBINK" ] && "$FBINK" -q -c -f 2>/dev/null           # start from a clean screen
    # No system locale: the Kindle sets LC_ALL=en_US.utf8, whose locale data
    # doesn't suit our bundled glibc (pattern matching breaks, e.g. finding
    # the touchscreen). Chromium has its own language settings.
    unset LD_PRELOAD LD_LIBRARY_PATH DISPLAY LANG LC_ALL LANGUAGE LOCPATH

    # Screen size for the window (the backend fills the screen anyway)
    W=1264 H=1680
    if [ -r /sys/class/graphics/fb0/virtual_size ]; then
        W=$(cut -d, -f1 /sys/class/graphics/fb0/virtual_size)
    fi
    SCALE=${KOBROWSER_SCALE:-2}

    LD=ld-linux-armhf.so.3 PRELOAD=${KOBROWSER_PRELOAD:-} JS=--jitless ONE=
    if [ "$OLD_KERNEL" = 1 ]; then
        LD=ld-linux-old-kernel.so.3 PRELOAD="$DIR/lib/touchfix.so${PRELOAD:+ $PRELOAD}"
        # One process instead of three saves about 100 MB.
        ONE=--single-process
        # Fast JavaScript; after a crash the safe mode is used until the file
        # "nojit" is deleted.
        [ -e "$DIR/nojit" ] || JS=--no-jitless
        strip_init; rm -f "$TMP/kobrowser.drawn"
        say "Starting"
    fi

    log "starting on $DEVICE: $url"
    [ "$OLD_KERNEL" = 1 ] && log "old kernel mode, $(avail_mb) MB available"
    # KOBROWSER_PRELOAD: a debugging library loaded first (ld.so --preload).
    "$DIR/lib/$LD" --library-path "$DIR/lib" ${PRELOAD:+--preload "$PRELOAD"} "$DIR/bin/content_shell" \
        --browser-subprocess-path="$DIR/bin/content_shell.sh" \
        --no-zygote --no-sandbox --ozone-platform=fbdev \
        --user-data-dir="$PROFILE" --disk-cache-dir="$TMP/kobrowser-cache" --disk-cache-size=33554432 \
        --disable-dev-shm-usage \
        --remote-debugging-port=9222 --remote-debugging-address=127.0.0.1 \
        --js-flags=$JS \
        --disable-gpu --in-process-gpu --disable-gpu-compositing --disable-software-rasterizer \
        --enable-low-end-device-mode --disable-site-isolation-trials --renderer-process-limit=1 \
        --force-device-scale-factor="$SCALE" \
        --disable-background-networking --disable-component-update --mute-audio \
        --enable-features=NetworkServiceInProcess2 --disable-smooth-scrolling \
        --enable-logging=stderr $ONE ${KOBROWSER_FLAGS:-} "$url" >> "$LOG" 2>&1 < /dev/null &
    bpid=$!
    echo $bpid > "$PIDFILE"
    if [ "$OLD_KERNEL" = 1 ]; then
        echo 900 > /proc/$bpid/oom_score_adj 2>/dev/null
        guard $bpid &
        gpid=$!
        echo -900 > /proc/$gpid/oom_score_adj 2>/dev/null
        # Sleep isn't handled while the UI is stopped: stay awake meanwhile.
        [ "$DEVICE" = kindle ] && lipc-set-prop com.lab126.powerd preventScreenSaver 1 2>/dev/null
    fi

    # Freeze the caller (KOReader) while the browser owns the screen.
    if [ -n "${KO_PID:-}" ]; then
        sleep 2
        kill -STOP "$KO_PID" 2>/dev/null && log "froze $KO_PID"
    fi

    wait $bpid
    rc=$?
    log "browser exited ($rc)"
    if [ "$OLD_KERNEL" = 1 ]; then
        kill $gpid 2>/dev/null
        case $rc in 132|133|134|135|139)
            [ $JS = --no-jitless ] && : > "$DIR/nojit" && log "crashed, next time without fast JavaScript" ;;
        esac
        [ "$DEVICE" = kindle ] && lipc-set-prop com.lab126.powerd preventScreenSaver 0 2>/dev/null
        log "least memory $(cat "$TMP/kobrowser.minmem" 2>/dev/null) MB"
        cp "$LOG" "$DIR/last.log" 2>/dev/null   # readable over USB
    fi
    rm -f "$PIDFILE"
    [ -n "${KO_PID:-}" ] && kill -CONT "$KO_PID" 2>/dev/null
    return 0
}

case "${1:-}" in
    run) shift; run_browser "$@" ;;
    launch)
        shift
        take_screen
        trap 'give_back_screen' EXIT
        run_browser "$@"
        ;;
    stop)
        p=$(browser_pid) && kill "$p" && echo stopping || echo "not running" ;;
    status)
        browser_pid >/dev/null && echo running || echo "not running" ;;
    *)
        echo "usage: run.sh run [url] | launch [url] | stop | status"; exit 2 ;;
esac
