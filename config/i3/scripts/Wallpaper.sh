#!/usr/bin/env bash
# feh replacement for swww/awww. Usage: Wallpaper.sh --select | --random | --restore | --set FILE | --cycle FILE
#
# The wallpaper you pick is remembered in ~/.local/state/i3wm-dots/wallpaper (not in ~/.cache, which cleaners and
# some systems empty at boot - then a random picture used to come back). --restore puts it back: at login, after
# the screens are set up (Settings > Displays), and whenever a screen is plugged in, unplugged or rearranged
# (AutoTiling.py watches i3 for that), so it is drawn for the real layout and never ends up misaligned.
# The same picture fills every monitor. Settings > Wallpaper can also change it every so often (WallCycle.sh, which
# uses --cycle: a change that is not your pick, like the first wallpaper). A wallpaper you pick yourself (--select, --random, --set) stays: picking one turns that slideshow off,
# with a notification - else it would change the picture again at the next login. A copy of the picture is kept
# (~/.local/state/i3wm-dots/wallpaper-copy.*), so it still comes back if the file is moved, deleted, or was somewhere
# that does not last (a download in /tmp, a USB stick).
# shellcheck disable=SC1091
. "${XDG_CONFIG_HOME:-$HOME/.config}/i3/scripts/compat.sh"   # flock, setsid, sed_inplace, pick_random everywhere
WALL_DIR="${WALL_DIR:-$HOME/Pictures/wallpapers}"
cache="${XDG_CACHE_HOME:-$HOME/.cache}/i3"; mkdir -p "$cache"
state="${XDG_STATE_HOME:-$HOME/.local/state}/i3wm-dots"; mkdir -p "$state"
saved="$state/wallpaper"
copy="$state/wallpaper-copy"
cfg="${XDG_CONFIG_HOME:-$HOME/.config}/i3"

list() { find -L "$WALL_DIR" -type f \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \) | sort; }

draw() {   # draw FILE on every monitor, and point the lock screen and the rofi themes at it
  local f="$1"
  # one at a time: login and a screen change can ask together
  exec 8>"$cache/wallpaper.lock"; flock -w 10 8
  feh --no-fehbg --bg-fill "$f"
  ln -sfn "$f" "$cache/current_wallpaper"
  "$cfg/scripts/RofiFocusedWallpaperLink.sh" >/dev/null 2>&1 || true
}

keep_copy() {   # keep_copy FILE: the one copy of the wallpaper (a picture restored from that copy is already it)
  local f="$1" ext
  case "$f" in "$copy".*) return 0 ;; esac
  ext=$(printf '%s' "${f##*.}" | tr '[:upper:]' '[:lower:]')
  case "$ext" in jpg|jpeg|png|webp) ;; *) ext=img ;; esac
  cp -f "$f" "$state/.wallpaper-copy.tmp" 2>/dev/null || { rm -f "$state/.wallpaper-copy.tmp"; return 0; }
  for old in "$copy".*; do [ -e "$old" ] && [ "$old" != "$copy.$ext" ] && rm -f "$old"; done
  mv -f "$state/.wallpaper-copy.tmp" "$copy.$ext"
}

slideshow_off() {   # a wallpaper picked by hand stays: the slideshow (Settings > Wallpaper) goes off, and says so
  grep -q '^enabled=1' "$state/wallcycle.conf" 2>/dev/null || return 0
  # (the Settings window's own choice too - the next login writes the slideshow's file from it)
  python3 "$cfg/scripts/SettingsGUI.py" --wallcycle-off >/dev/null 2>&1 \
    || sed_inplace 's/^enabled=1$/enabled=0/' "$state/wallcycle.conf"
  "$cfg/scripts/WallCycle.sh" --stop >/dev/null 2>&1
  notify-send -a i3wm-dots "Wallpaper slideshow off" \
    "So the picture you picked stays after a restart. Turn the slideshow on again in Settings > Wallpaper." 2>/dev/null
}

set_wall() {   # set_wall FILE [cycle]: use it and remember it (cycle: the slideshow's next picture)
  local f
  f=$(readlink -f "$1") || exit 1
  [ -f "$f" ] || { notify-send "Wallpaper" "not found: $f"; exit 1; }
  printf '%s\n' "$f" >"$saved.tmp" && mv -f "$saved.tmp" "$saved"     # remember it (written whole, never half)
  date +%s >"$state/wallcycle-last"      # (the slideshow, Settings > Wallpaper, waits its full time from now)
  draw "$f"
  keep_copy "$f"
  [ "${2:-}" = cycle ] || slideshow_off
}

chosen() {   # the remembered wallpaper: the picture if it is still there, else the copy kept of it
  local f="" c
  [ -f "$saved" ] && f=$(head -n1 "$saved")
  # (older versions kept it only as a link in ~/.cache)
  [ -z "$f" ] && [ -e "$cache/current_wallpaper" ] && f=$(readlink -f "$cache/current_wallpaper")
  if [ -n "$f" ] && [ -f "$f" ]; then printf '%s\n' "$f"; return 0; fi
  if [ -n "$f" ]; then for c in "$copy".*; do [ -f "$c" ] && { printf '%s\n' "$c"; return 0; }; done; fi
  return 1
}

case "$1" in
  --set)     set_wall "$2" ;;
  --cycle)   set_wall "$2" cycle ;;
  --restore)
    f=$(chosen)
    if [ -n "$f" ]; then
      [ -f "$saved" ] || printf '%s\n' "$f" >"$saved"
      draw "$f"
      ls "$copy".* >/dev/null 2>&1 || keep_copy "$f"     # (picked before copies were kept: one now)
    else
      # nothing picked yet: the default one, else any (not a pick of yours: the slideshow is left as it is)
      f="$WALL_DIR/night-streetlights.jpg"
      [ -f "$f" ] || f=$(list | pick_random)
      [ -n "$f" ] && set_wall "$f" cycle
    fi ;;
  --random)  f=$(list | pick_random); if [ -n "$f" ]; then set_wall "$f"; else notify-send "Wallpaper" "no images in $WALL_DIR"; fi ;;
  --select|"")
    pkill -x rofi 2>/dev/null
    sel=$(list | while read -r p; do printf '%s\0icon\x1f%s\n' "$(basename "$p")" "$p"; done |
          rofi -dmenu -i -show-icons -p "Wallpaper" -config "$cfg/rofi/config-wallpaper.rasi")
    [ -n "$sel" ] && set_wall "$(list | awk -F/ -v s="$sel" '$NF==s{print; exit}')" ;;
esac
