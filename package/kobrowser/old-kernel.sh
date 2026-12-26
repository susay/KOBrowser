# shellcheck shell=sh
# Sourced by run.sh on Linux before 3.2 only (Kindle Paperwhite 3 and similar:
# kernel 3.0.35, 512 MB, no swap). See build/old-kernel/README.md.
#
#   KOBROWSER_MIN_MB   end the browser below this much available memory (45)
#   KOBROWSER_NOTOUCH  ... if there is no first touch within these seconds (300)
#   KOBROWSER_STATUS   0: no loading indicator

# --- memory guard ------------------------------------------------------------
# Without swap, a full memory freezes the whole Kindle. End the browser first.
# Counts free memory plus file cache; the browser's own program code is in the
# cache too, so well before 0 everything only waits for the flash.
avail_mb() {
    f=0 b=0 c=0 h=0
    while read -r k v _; do
        case $k in MemFree:) f=$v;; Buffers:) b=$v;; Cached:) c=$v;; Shmem:) h=$v;; esac
    done < /proc/meminfo
    echo $(( (f + b + c - h) / 1024 ))
}
cpu_ticks() {   # cpu time of <pid>, 1/100 s
    read -r st 2>/dev/null < /proc/$1/stat || return 1
    set -- ${st##*) }
    echo $(( ${12} + ${13} ))
}
# A small status text in the bottom right corner. What it covers is saved and
# put back, unless the browser has painted there in the meantime.
FB=${FBDEV_DEVICE:-/dev/fb0} STRIP=64
strip_init() {
    FBS=$(cat ${FBSYS:-/sys/class/graphics/fb0}/stride 2>/dev/null)
    m=$(sed -n '1s/^.*:\([0-9]*\)x\([0-9]*\).*$/\1 \2/p' ${FBSYS:-/sys/class/graphics/fb0}/modes 2>/dev/null)
    FBW=${m% *} FBH=${m#* }
    [ -n "$FBS" ] && [ -n "$FBH" ] && [ "$FBH" -gt "$STRIP" ] || FBS=
}
strip_get() { dd if="$FB" bs="$FBS" skip=$((FBH - STRIP)) count=$STRIP 2>/dev/null > "$1"; }
say() {
    [ "${KOBROWSER_STATUS:-1}" = 1 ] && [ -x "$KO_DIR/fbink" ] || return 0
    if [ -n "$FBS" ]; then
        strip_get "$TMP/kobrowser.now"
        # not our own last line: this is page content, remember it
        cmp -s "$TMP/kobrowser.now" "$TMP/kobrowser.drawn" || mv "$TMP/kobrowser.now" "$TMP/kobrowser.under"
    fi
    "$KO_DIR/fbink" -q -S 2 -y -1 -x -$((${#1} + 2)) " $1 " >/dev/null 2>&1
    [ -n "$FBS" ] && strip_get "$TMP/kobrowser.drawn"
}
unsay() {
    [ -n "$FBS" ] && [ -s "$TMP/kobrowser.drawn" ] || return 0
    strip_get "$TMP/kobrowser.now"
    if cmp -s "$TMP/kobrowser.now" "$TMP/kobrowser.drawn"; then
        dd if="$TMP/kobrowser.under" of="$FB" bs="$FBS" seek=$((FBH - STRIP)) conv=notrunc 2>/dev/null
        "$KO_DIR/fbink" -q -s top=$((FBH - STRIP)),left=0,width=$FBW,height=$STRIP >/dev/null 2>&1
    fi
    rm -f "$TMP/kobrowser.drawn"
}
guard() {   # guard <pid>
    low=0 min=99999 n=0 busy=0 idle=0 quiet=0 old=0 seen=0
    rm -f "$TMP/kobrowser.touch" "$TMP/kobrowser.power"
    while kill -0 "$1" 2>/dev/null; do
        a=$(avail_mb); n=$((n + 1)); quiet=$((quiet + 1))
        [ "$a" -lt "$min" ] && min=$a && echo "$min" > "$TMP/kobrowser.minmem"
        if [ "$a" -lt "${KOBROWSER_MIN_MB:-45}" ]; then low=$((low + 1)); else low=0; fi
        why=
        [ $low -ge 4 ] && why="memory full ($a MB)"
        [ -e "$TMP/kobrowser.touch" ] && { rm -f "$TMP/kobrowser.touch"; [ $seen = 0 ] && log "first touch"; seen=1; quiet=0; }
        [ -e "$TMP/kobrowser.power" ] && why="power button"
        [ $seen = 0 ] && [ $quiet -ge "${KOBROWSER_NOTOUCH:-300}" ] && why="no touch since the start"
        [ $quiet -ge 1800 ] && why="no touch for 30 minutes"
        if [ -n "$why" ]; then
            log "guard: $why, ending the browser"
            say "Closing: $why"
            kill -9 "$1" 2>/dev/null
            return
        fi
        # Is it working or idle? Show it, so a slow page isn't taken for a hang.
        t=$(cpu_ticks "$1") || t=$old
        if [ $((t - old)) -ge 70 ]; then
            busy=$((busy + 1)) idle=0
            # Pages that never rest (animations): stop showing after 2 minutes.
            if [ $busy = 120 ]; then unsay; elif [ $busy -lt 120 ] && [ $((busy % 5)) = 3 ]; then say "$busy s ..."; fi
        elif [ $busy -gt 0 ]; then
            idle=$((idle + 1))
            [ $idle = 2 ] && { [ $busy -ge 3 ] && { unsay; log "loaded after $busy s, $a MB available"; }; busy=0; }
        fi
        old=$t
        if [ $((n % 15)) = 0 ]; then   # keep a copy that survives a hard restart
            log "$n s: $a MB available, busy $busy s"
            cp "$LOG" "$DIR/last.log" 2>/dev/null
        fi
        sleep 1
    done
}

# --- system UI ---------------------------------------------------------------
# Stop the Kindle UI instead of freezing it, to free its memory. That ends us
# with TERM, hence the trap.
old_take_screen() {
    echo gui >> "$TMP/kobrowser.state"
    trap '' TERM
    stop lab126_gui >/dev/null 2>&1
    sleep 2
    trap - TERM
}
old_give_back_screen() { (cd / && start lab126_gui >/dev/null 2>&1); }
