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
#
# used_percentage is relative to the auto-compact window, which differs per model and is not
# in the input, so it is derived from tokens / percentage. Below 20% the whole-number
# percentage is too coarse for that, so only the token count is shown.
ctx=$(printf '%s' "$input" | jq -r '
  def human: if . >= 1000000 then "\(. / 100000 | round / 10)M" else "\(. / 1000 | round)k" end;
  (.context_window // {}) as $c
  | ($c.used_percentage // empty | floor) as $pct
  | ($c.total_input_tokens // 0) as $tokens
  | ($c.context_window_size // 0) as $max
  | (if $max > 0 and $tokens > 0 then $tokens * 100 / $max | floor else $pct end) as $of_max
  | (if $pct >= 20 and $tokens > 0 then
       ($tokens * 100 / $pct) as $w
       | (if $w >= 500000 then 100000 else 50000 end) as $step
       | ($w / $step | round * $step)
       | if $max > 0 and . > $max then $max else . end
       | "/" + human
     else "" end) as $window
  | "\($pct) \($of_max) " + (if $tokens > 0 then ($tokens | human) + $window else "" end)
  ' 2>/dev/null)

# Color tracks tokens against the model's max context length, not the auto-compact window:
# green -> yellow -> red, fully red from 60%.
if [ -n "$ctx" ]; then
  read -r pct of_max tokens <<<"$ctx"
  t=$(( of_max > 60 ? 60 : of_max ))
  r=$(( t * 510 / 60 )); [ "$r" -gt 255 ] && r=255
  g=$(( (60 - t) * 510 / 60 )); [ "$g" -gt 255 ] && g=255
  bar ctx "$pct" "38;2;$r;$g;0"
  [ -n "$tokens" ] && printf ' \033[38;5;245m%s\033[0m' "$tokens"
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
