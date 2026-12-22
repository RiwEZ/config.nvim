#!/usr/bin/env bash
# Claude Code statusline: session name, then the caveman/ponytail mode badges.
#
# session_name is absent until the session has a custom name (--name or /rename)
# or an AI-generated title, so fall back to the first 8 chars of session_id —
# still enough to tell two terminals apart.
#
# The plugin badge scripts are called with stdin closed: they read their own flag
# files, not the statusline JSON, and would otherwise inherit an already-drained
# stdin. Their paths are globbed rather than pinned so a plugin update doesn't
# silently drop the badge; the newest match wins if several versions are cached.

input=$(cat)

name=$(printf '%s' "$input" | jq -r '.session_name // (.session_id // "" | .[0:8]) // ""' 2>/dev/null)
if [ -z "$name" ] || [ "$name" = "null" ]; then
  name="session"
fi

printf '\033[38;5;110m%s\033[0m' "$name"

newest() {
  local match newest= t best=0
  for match in $1; do
    [ -f "$match" ] || continue
    # GNU stat first: on Linux `stat -f` means filesystem status and succeeds with junk;
    # BSD/macOS stat rejects -c, so it falls through to -f %m.
    t=$(stat -c %Y "$match" 2>/dev/null || stat -f %m "$match" 2>/dev/null || echo 0)
    [ "$t" -ge "$best" ] && best=$t && newest=$match
  done
  printf '%s' "$newest"
}

for pattern in \
  "$HOME/.claude/plugins/cache/caveman/caveman/*/src/hooks/caveman-statusline.sh" \
  "$HOME/.claude/plugins/cache/ponytail/ponytail/*/hooks/ponytail-statusline.sh"; do
  script=$(newest "$pattern")
  [ -n "$script" ] || continue
  badge=$(bash "$script" </dev/null 2>/dev/null)
  [ -n "$badge" ] && printf ' %s' "$badge"
done

# color is an SGR foreground spec: 38;5;N (256-color) or 38;2;R;G;B (truecolor).
bar() {
  local label=$1 pct=$2 color=$3 filled bar="" i
  filled=$(( (pct + 5) / 10 )); [ "$filled" -gt 10 ] && filled=10
  for i in 1 2 3 4 5 6 7 8 9 10; do
    if [ "$i" -le "$filled" ]; then bar+="█"; else bar+="░"; fi
  done
  printf ' \033[%sm%s %s %s%%\033[0m' "$color" "$label" "$bar" "$pct"
}

# Context usage, right of the badges. used_percentage is null before the first API
# call and again after /compact, so render nothing rather than a misleading 0%.
ctx=$(printf '%s' "$input" | jq -r '.context_window.used_percentage // empty | floor' 2>/dev/null)

# Whole bar shifts green -> yellow -> red as usage climbs, fully red from 60%.
if [ -n "$ctx" ]; then
  t=$(( ctx > 60 ? 60 : ctx ))
  r=$(( t * 510 / 60 )); [ "$r" -gt 255 ] && r=255
  g=$(( (60 - t) * 510 / 60 )); [ "$g" -gt 255 ] && g=255
  bar ctx "$ctx" "38;2;$r;$g;0"
fi

# Weekly limit vs. how far through its 7-day window we are. Gray blocks: usage within the
# time elapsed; red blocks: usage ahead of time; blue track: time elapsed, not yet used.
# rate_limits only exists on subscription plans, after the session's first API response.
week=$(printf '%s' "$input" | jq -r '
  (.rate_limits.seven_day // {}) as $w
  | if ($w.used_percentage // null) == null or ($w.resets_at // null) == null then ""
    else
      ((now - ($w.resets_at - 604800)) / 6048 | floor | [., 0] | max | [., 100] | min) as $elapsed
      | "\($w.used_percentage | floor) \($elapsed)"
    end' 2>/dev/null)

if [ -n "$week" ]; then
  read -r used elapsed <<<"$week"
  u=$(( (used + 5) / 10 )); [ "$u" -gt 10 ] && u=10
  e=$(( (elapsed + 5) / 10 ))
  color=245
  [ "$used" -gt "$elapsed" ] && color=203
  wbar=""
  for i in 1 2 3 4 5 6 7 8 9 10; do
    if [ "$i" -le "$u" ]; then
      if [ "$i" -le "$e" ]; then wbar+="\033[38;5;245m█"; else wbar+="\033[38;5;203m█"; fi
    elif [ "$i" -le "$e" ]; then
      wbar+="\033[38;5;75m░"
    else
      wbar+="\033[38;5;240m░"
    fi
  done
  printf " \033[38;5;%sm7d ${wbar} \033[38;5;%sm%s%%\033[0m" "$color" "$color" "$used"
fi
