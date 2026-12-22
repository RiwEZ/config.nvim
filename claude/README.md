# Claude Code status line

Shows the session name, the caveman/ponytail mode badges (when those plugins are
installed), a context-usage bar that goes green to red by 60%, and a weekly-limit
bar: gray blocks for usage, red where usage runs ahead of the week, and a blue track
for time elapsed since the last reset.

Needs `bash` and `jq`. The context bar uses 24-bit color.

## Install

```sh
mkdir -p ~/.claude
ln -sf ~/.config/nvim/claude/statusline.sh ~/.claude/statusline.sh

f=~/.claude/settings.json; [ -f "$f" ] || echo '{}' > "$f"
jq '.statusLine = {"type":"command","command":"bash \"$HOME/.claude/statusline.sh\""}' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
```
