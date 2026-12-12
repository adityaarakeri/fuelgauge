#!/usr/bin/env bash
# fuelgauge: folder, git branch, model, effort, color-coded progress bars
# Works on macOS, Linux, WSL2

input=$(cat)

# Debug: set FUELGAUGE_DEBUG=1 to save the JSON Claude Code sends, e.g. to see
# whether rate_limits is present. Written to $TMPDIR (or /tmp).
case "${FUELGAUGE_DEBUG:-}" in
  1|true|TRUE|yes|on) printf '%s' "$input" > "${TMPDIR:-/tmp}/fuelgauge-input.json" 2>/dev/null ;;
esac

# --- Style ---
BOLD='\033[1m'; DIM='\033[2m'; RESET='\033[0m'
CYAN='\033[36m'; MAGENTA='\033[35m'; YELLOW='\033[33m'
GREEN_C='\033[38;5;114m'; YELLOW_C='\033[38;5;221m'; RED_C='\033[38;5;203m'

# --- Parse JSON (jq) ---
if ! command -v jq >/dev/null 2>&1; then
  printf 'fuelgauge: jq not found. Install jq (brew/apt/winget) and reload Claude Code.'
  exit 0
fi

# --- Remember the last rate limits so 5h/7d show right after a restart ---
# Claude Code sends rate_limits only after the first reply of a session. Until
# then, show the last values seen (marked ~), dropping any window that has reset.
rl_cache="${XDG_CACHE_HOME:-$HOME/.cache}/fuelgauge/rate_limits.json"
rl_mark=""
if printf '%s' "$input" | jq -e '.rate_limits | type == "object"' >/dev/null 2>&1; then
  mkdir -p "${rl_cache%/*}" 2>/dev/null \
    && printf '%s' "$input" | jq -c --argjson now "$(date +%s)" '{saved_at: $now, rate_limits}' > "$rl_cache.$$" 2>/dev/null \
    && mv -f "$rl_cache.$$" "$rl_cache" 2>/dev/null
  rm -f "$rl_cache.$$" 2>/dev/null
elif [ -f "$rl_cache" ]; then
  merged=$(printf '%s' "$input" | jq -c --argjson now "$(date +%s)" --slurpfile c "$rl_cache" '
    def epoch: if type == "number" then (if . > 1e12 then ./1000 else . end | floor)
      elif type == "string" then (try (sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z") | fromdateiso8601) catch null)
      else null end;
    {five_hour: 18000, seven_day: 604800} as $len
    | ($c[0].saved_at // 0) as $saved
    | (($c[0].rate_limits // {}) | with_entries(select(
        (.value.resets_at | epoch) as $r
        | if $r != null then $r > $now else $saved + ($len[.key] // 0) > $now end))) as $rl
    | if ($rl | length) > 0 then . + {rate_limits: $rl} else empty end' 2>/dev/null)
  if [ -n "$merged" ]; then input=$merged; rl_mark="~"; fi
fi

j() { printf '%s' "$input" | jq -r "$1"; }

cwd=$(j '.workspace.current_dir // .cwd // "."')
ctx=$(j '(.context_window.used_percentage // 0) | floor')
# 5h/7d are empty when Claude Code doesn't send them (API users, before the first reply)
fivehr=$(j '.rate_limits.five_hour.used_percentage // empty | floor')
sevenday=$(j '.rate_limits.seven_day.used_percentage // empty | floor')
model=$(j 'if (.model | type) == "object" then (.model.display_name // .model.id // "") else (.model // "") end')
model_id=$(j 'if (.model | type) == "object" then (.model.id // "") else (.model // "") end')
effort=$(j '.effort.level // empty')
added=$(j '.cost.total_lines_added // empty')
removed=$(j '.cost.total_lines_removed // empty')
# 5h reset as epoch seconds; accepts epoch s/ms or an ISO-8601 string
five_reset=$(j '
  .rate_limits.five_hour.resets_at // empty
  | if type == "number" then (if . > 1e12 then ./1000 else . end | floor)
    else (try (sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z") | fromdateiso8601) catch empty)
    end')

# Shorten fallback model ids: claude-sonnet-4-6 → sonnet-4.6
if [[ -n "$model" && "$model" == claude-* ]]; then
  model="${model#claude-}"
  model=$(printf '%s' "$model" | sed 's/-\([0-9]*\)$/.\1/')
fi

# --- Folder (basename, ~ for home) ---
folder="${cwd/#$HOME/~}"
folder="${folder##*/}"
[ -z "$folder" ] && folder="~"

# --- Git branch, with * when there are uncommitted changes ---
branch=$(git -C "$cwd" --no-optional-locks symbolic-ref --short HEAD 2>/dev/null \
      || git -C "$cwd" --no-optional-locks rev-parse --short HEAD 2>/dev/null)
if [ -n "$branch" ] && [ -n "$(git -C "$cwd" --no-optional-locks status --porcelain 2>/dev/null | head -1)" ]; then
  branch="${branch}*"
fi

# --- Effort: green at the model's default, yellow below, red above ---
# Anthropic defaults: medium on Opus 5.5 and Haiku 5.5, high elsewhere.
effort_rank() {
  case "$1" in
    low) echo 1 ;; medium) echo 2 ;; high) echo 3 ;; xhigh) echo 4 ;; max) echo 5 ;; *) echo 0 ;;
  esac
}
effort_str=""
if [ -n "$effort" ]; then
  case "$model_id" in
    *opus-5-5*|*haiku-5-5*) default_effort="medium" ;;
    *)                      default_effort="high" ;;
  esac
  cur=$(effort_rank "$effort"); def=$(effort_rank "$default_effort")
  if   [ "$cur" -eq 0 ];      then ecolor="$DIM"
  elif [ "$cur" -eq "$def" ]; then ecolor="$GREEN_C"
  elif [ "$cur" -lt "$def" ]; then ecolor="$YELLOW_C"
  else                             ecolor="$RED_C"
  fi
  effort_str="${DIM}effort ${RESET}${ecolor}${effort}${RESET}"
fi

# --- Gauge: make_bar <pct> <label> <color> [mark] ---
# Plain colored percentage by default; set FUELGAUGE_BARS=1 to add progress bars.
make_bar() {
  local pct=$1 label=$2 color=$3 mark=${4:-} width=10
  case "${FUELGAUGE_BARS:-}" in
    1|true|TRUE|yes|on) ;;
    *) printf '%b%s%b %b%s%d%%%b' "$DIM" "$label" "$RESET" "$color" "$mark" "$pct" "$RESET"; return ;;
  esac
  local filled=$(((pct * width + 50) / 100))
  [ "$filled" -gt "$width" ] && filled=$width
  [ "$filled" -lt 0 ] && filled=0
  local empty=$((width - filled))

  local bar="" i
  i=0; while [ "$i" -lt "$filled" ]; do bar="${bar}█"; i=$((i+1)); done
  i=0; while [ "$i" -lt "$empty"  ]; do bar="${bar}░"; i=$((i+1)); done

  printf '%b%s%b %b%s%b %4s%b' "$DIM" "$label" "$RESET" "$color" "$bar" "$RESET" "${mark}${pct}%" "$RESET"
}

# Context is % used: green under 50, yellow 50–79, red 80+
used_color() {
  if   [ "$1" -ge 80 ]; then printf '%s' "$RED_C"
  elif [ "$1" -ge 50 ]; then printf '%s' "$YELLOW_C"
  else                       printf '%s' "$GREEN_C"
  fi
}

# Rate limits are % left: green 50+, yellow 20–49, red under 20
left_color() {
  if   [ "$1" -ge 50 ]; then printf '%s' "$GREEN_C"
  elif [ "$1" -ge 20 ]; then printf '%s' "$YELLOW_C"
  else                       printf '%s' "$RED_C"
  fi
}

left_bar() {
  local used=$1 label=$2 left
  left=$((100 - used)); [ "$left" -lt 0 ] && left=0
  make_bar "$left" "$label" "$(left_color "$left")" "$rl_mark"
}

# --- Time until the 5h window resets ---
reset_str=""
if [ -n "$five_reset" ]; then
  secs=$((five_reset - $(date +%s)))
  if [ "$secs" -gt 0 ]; then
    h=$((secs / 3600)); m=$(((secs % 3600) / 60))
    if [ "$h" -gt 0 ]; then reset_str=" ${DIM}resets ${h}h${m}m${RESET}"
    else                    reset_str=" ${DIM}resets ${m}m${RESET}"
    fi
  fi
fi

SEP="${DIM} │ ${RESET}"
out="${BOLD}${MAGENTA}${folder}${RESET}"
[ -n "$branch" ]     && out+="${SEP}${CYAN}(${branch})${RESET}"
[ -n "$model"  ]     && out+="${SEP}${DIM}${YELLOW}${model}${RESET}"
[ -n "$effort_str" ] && out+="${SEP}${effort_str}"
out+="${SEP}$(make_bar "$ctx" "ctx" "$(used_color "$ctx")")"
[ -n "$fivehr" ]     && out+="${SEP}$(left_bar "$fivehr" "5h left")${reset_str}"
[ -n "$sevenday" ]   && out+="${SEP}$(left_bar "$sevenday" "7d left")"
if [ -n "$added" ] || [ -n "$removed" ]; then
  out+="${SEP}${GREEN_C}+${added:-0}${RESET} ${RED_C}-${removed:-0}${RESET}"
fi

printf '%b' "$out"
