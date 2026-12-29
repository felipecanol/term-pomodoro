#!/usr/bin/env bash
set -u

CONFIG_FILE="${POMODORO_CONFIG:-$HOME/.config/pomodoro-tui/config.conf}"

# Valores por defecto
WORK_MIN=25
SHORT_BREAK_MIN=5
LONG_BREAK_MIN=15
CYCLES_BEFORE_LONG_BREAK=4
ENABLE_DESKTOP_NOTIFY=true
ENABLE_SOUND=true
AUTO_ADVANCE=false
DATA_DIR="$HOME/.config/pomodoro-tui"
LOG_FILE="$DATA_DIR/history.json"

mkdir -p "$DATA_DIR"
if [[ ! -f "$CONFIG_FILE" ]]; then
  cat > "$CONFIG_FILE" <<'EOF'
WORK_MIN=25
SHORT_BREAK_MIN=5
LONG_BREAK_MIN=15
CYCLES_BEFORE_LONG_BREAK=4
ENABLE_DESKTOP_NOTIFY=true
ENABLE_SOUND=true
AUTO_ADVANCE=false
EOF
fi

# Cargar configuración de forma segura
while IFS='=' read -r key val; do
  key="${key//[[:space:]]/}"
  if [[ -z "$key" ]]; then
    continue
  fi
  if [[ "$key" == \#* ]]; then
    continue
  fi
  val="${val%%#*}"
  val="$(echo "$val" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e 's/^"//' -e 's/"$//')"
  val="${val/#\$HOME/$HOME}"
  case "$key" in
    WORK_MIN|SHORT_BREAK_MIN|LONG_BREAK_MIN|CYCLES_BEFORE_LONG_BREAK)
      if [[ "$val" =~ ^[0-9]+$ ]]; then
        printf -v "$key" '%s' "$val"
      fi
      ;;
    ENABLE_DESKTOP_NOTIFY|ENABLE_SOUND|AUTO_ADVANCE)
      case "$val" in
        true|false) printf -v "$key" '%s' "$val" ;;
      esac
      ;;
    DATA_DIR|LOG_FILE)
      if [[ -n "$val" ]]; then
        printf -v "$key" '%s' "$val"
      fi
      ;;
  esac
done < "$CONFIG_FILE"

mkdir -p "$(dirname "$LOG_FILE")"
if [[ ! -f "$LOG_FILE" ]]; then
  printf '[]\n' > "$LOG_FILE"
fi

# Estado del temporizador
PHASE="work"          # work | short_break | long_break
CYCLE=1               # Ciclo actual de trabajo
TASK="Bloque general"
PAUSED=false
RUNNING=true
REMAINING=$((WORK_MIN * 60))
TOTAL_SEC=$((WORK_MIN * 60))
SESSION_ID="$(date +%s)-$$"
PAUSES_IN_PHASE=0
LAST_TICK=$(date +%s)

# Colores ANSI (byte ESC real)
ESC=$'\033'
RESET="${ESC}[0m"
BOLD="${ESC}[1m"
DIM="${ESC}[2m"
RED="${ESC}[31m"
GREEN="${ESC}[32m"
YELLOW="${ESC}[33m"
BLUE="${ESC}[34m"
CYAN="${ESC}[36m"

json_escape() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\r'/}"
  s="${s//$'\t'/\\t}"
  printf '%s' "$s"
}

log_event() {
  local event="$1"
  local note="${2:-}"
  local ts now_iso entry tmp
  ts=$(date +%s)
  now_iso=$(date -u +"%Y-%m-%dT%H:%M:%SZ" 2>/dev/null || date +"%Y-%m-%dT%H:%M:%S%z")

  entry=$(printf '{"timestamp":"%s","epoch":%d,"session_id":"%s","event":"%s","phase":"%s","cycle":%d,"task":"%s","remaining_sec":%d,"note":"%s"}' \
    "$(json_escape "$now_iso")" \
    "$ts" \
    "$(json_escape "$SESSION_ID")" \
    "$(json_escape "$event")" \
    "$(json_escape "$PHASE")" \
    "$CYCLE" \
    "$(json_escape "$TASK")" \
    "$REMAINING" \
    "$(json_escape "$note")")

  if command -v jq >/dev/null 2>&1; then
    tmp=$(mktemp)
    jq --argjson item "$entry" '. + [$item]' "$LOG_FILE" > "$tmp" && mv "$tmp" "$LOG_FILE"
  else
    tmp=$(mktemp)
    if grep -q '^\s*\[\s*\]\s*$' "$LOG_FILE"; then
      printf '[\n  %s\n]\n' "$entry" > "$tmp"
    else
      sed '$d' "$LOG_FILE" | sed '$s/$/,/' > "$tmp"
      printf '  %s\n]\n' "$entry" >> "$tmp"
    fi
    mv "$tmp" "$LOG_FILE"
  fi
}

notify_user() {
  local title="$1"
  local body="$2"

  if [[ "$ENABLE_DESKTOP_NOTIFY" == "true" ]]; then
    if command -v notify-send >/dev/null 2>&1; then
      notify-send -a "Pomodoro TUI" "$title" "$body" >/dev/null 2>&1 &
    elif command -v osascript >/dev/null 2>&1; then
      osascript -e "display notification \"$body\" with title \"$title\"" >/dev/null 2>&1 &
    elif command -v termux-notification >/dev/null 2>&1; then
      termux-notification --title "$title" --content "$body" >/dev/null 2>&1 &
    fi
  fi

  if [[ "$ENABLE_SOUND" == "true" ]]; then
    printf '\a'
    if command -v paplay >/dev/null 2>&1 && [[ -f /usr/share/sounds/freedesktop/stereo/complete.oga ]]; then
      paplay /usr/share/sounds/freedesktop/stereo/complete.oga >/dev/null 2>&1 &
    elif command -v afplay >/dev/null 2>&1 && [[ -f /System/Library/Sounds/Glass.aiff ]]; then
      afplay /System/Library/Sounds/Glass.aiff >/dev/null 2>&1 &
    fi
  fi
}

set_phase() {
  local next_phase="$1"
  PHASE="$next_phase"
  PAUSED=false
  PAUSES_IN_PHASE=0
  SESSION_ID="$(date +%s)-$$"

  case "$PHASE" in
    work)
      TOTAL_SEC=$((WORK_MIN * 60))
      notify_user "Pomodoro — Trabajo" "Comienza el bloque de trabajo ($WORK_MIN min): $TASK"
      ;;
    short_break)
      TOTAL_SEC=$((SHORT_BREAK_MIN * 60))
      notify_user "Pomodoro — Descanso corto" "Tómate $SHORT_BREAK_MIN min de descanso."
      ;;
    long_break)
      TOTAL_SEC=$((LONG_BREAK_MIN * 60))
      notify_user "Pomodoro — Descanso largo" "Excelente trabajo. Descanso largo de $LONG_BREAK_MIN min."
      ;;
  esac
  REMAINING=$TOTAL_SEC
  LAST_TICK=$(date +%s)
  log_event "phase_start" "auto_advance=$AUTO_ADVANCE"
}

advance_after_complete() {
  log_event "phase_completed" "pauses=$PAUSES_IN_PHASE"
  if [[ "$PHASE" == "work" ]]; then
    if (( CYCLE % CYCLES_BEFORE_LONG_BREAK == 0 )); then
      set_phase "long_break"
    else
      set_phase "short_break"
    fi
  else
    CYCLE=$((CYCLE + 1))
    set_phase "work"
  fi

  if [[ "$AUTO_ADVANCE" == "false" ]]; then
    PAUSED=true
    log_event "paused" "waiting_user_confirmation"
  fi
}

format_mm_ss() {
  local sec="$1"
  if (( sec < 0 )); then
    sec=0
  fi
  printf '%02d:%02d' $((sec / 60)) $((sec % 60))
}

draw_bar() {
  local width=36
  local elapsed=$((TOTAL_SEC - REMAINING))
  local filled=0
  if (( TOTAL_SEC > 0 )); then
    filled=$((elapsed * width / TOTAL_SEC))
  fi
  if (( filled < 0 )); then
    filled=0
  fi
  if (( filled > width )); then
    filled=width
  fi

  local bar=""
  for ((i = 0; i < filled; i++)); do bar+="█"; done
  for ((i = filled; i < width; i++)); do bar+="░"; done
  printf '[%s]' "$bar"
}

prompt_note_and_pause() {
  local note=""
  printf '\033[?25h'
  printf '\n%sMotivo de pausa (ej. reunión sorpresa, Slack, vacío para omitir): %s' "$YELLOW" "$RESET"
  read -r note
  printf '\033[?25l'
  PAUSED=true
  PAUSES_IN_PHASE=$((PAUSES_IN_PHASE + 1))
  LAST_TICK=$(date +%s)
  log_event "paused" "$note"
}

prompt_task() {
  local new_task=""
  printf '\033[?25h'
  printf '\n%sNueva tarea/bloque: %s' "$CYAN" "$RESET"
  read -r new_task
  printf '\033[?25l'
  if [[ -n "$new_task" ]]; then
    TASK="$new_task"
    log_event "task_changed" "$TASK"
  fi
  LAST_TICK=$(date +%s)
}

render_tui() {
  local phase_label phase_color status_label
  case "$PHASE" in
    work)        phase_label="TRABAJO";         phase_color="$RED" ;;
    short_break) phase_label="DESCANSO CORTO";  phase_color="$GREEN" ;;
    long_break)  phase_label="DESCANSO LARGO";  phase_color="$BLUE" ;;
  esac

  if [[ "$PAUSED" == "true" ]]; then
    status_label="${YELLOW}PAUSADO${RESET}"
  else
    status_label="${CYAN}ACTIVO${RESET}"
  fi

  clear
  printf '%s%s╔════════════════════════════════════════════════════════╗%s\n' "$BOLD" "$phase_color" "$RESET"
  printf '%s%s║                  POMODORO TUI (BASH)                   ║%s\n' "$BOLD" "$phase_color" "$RESET"
  printf '%s%s╚════════════════════════════════════════════════════════╝%s\n\n' "$BOLD" "$phase_color" "$RESET"
  printf '  Fase:    %s%s%s   |   Estado: %s\n' "$BOLD" "$phase_label" "$RESET" "$status_label"
  printf '  Ciclo:   #%d (descanso largo cada %d)   |   Pausas: %d\n' "$CYCLE" "$CYCLES_BEFORE_LONG_BREAK" "$PAUSES_IN_PHASE"
  printf '  Tarea:   %s%s%s\n\n' "$BOLD" "$TASK" "$RESET"
  printf '  Tiempo:  %s%s%s / %s\n' "$BOLD" "$(format_mm_ss "$REMAINING")" "$RESET" "$(format_mm_ss "$TOTAL_SEC")"
  printf '  Progreso %s%s%s\n\n' "$phase_color" "$(draw_bar)" "$RESET"
  printf '  %s[p]%s Pausar (con nota)   %s[r]%s Reanudar   %s[s]%s Saltar fase\n' "$BOLD" "$RESET" "$BOLD" "$RESET" "$BOLD" "$RESET"
  printf '  %s[t]%s Cambiar tarea       %s[x]%s Reiniciar  %s[q]%s Salir y guardar\n' "$BOLD" "$RESET" "$BOLD" "$RESET" "$BOLD" "$RESET"
  printf '\n  %sLog JSON: %s%s\n' "$DIM" "$LOG_FILE" "$RESET"
}

cleanup() {
  printf '\033[?25h\n'
  log_event "app_exit" "final_remaining=$REMAINING"
}
trap cleanup EXIT
printf '\033[?25l'

log_event "app_start" "config=$CONFIG_FILE"
notify_user "Pomodoro TUI iniciado" "Bloque de trabajo: $TASK ($WORK_MIN min)"

while "$RUNNING"; do
  now=$(date +%s)
  if [[ "$PAUSED" == "false" ]]; then
    elapsed=$((now - LAST_TICK))
    if (( elapsed > 0 )); then
      REMAINING=$((REMAINING - elapsed))
      LAST_TICK=$now
      if (( REMAINING <= 0 )); then
        REMAINING=0
        render_tui
        advance_after_complete
      fi
    fi
  else
    LAST_TICK=$now
  fi

  render_tui

  key=""
  if read -rsn1 -t 1 key 2>/dev/null; then
    case "$key" in
      p|P)
        if [[ "$PAUSED" == "false" ]]; then
          prompt_note_and_pause
        fi
        ;;
      r|R)
        if [[ "$PAUSED" == "true" ]]; then
          PAUSED=false
          LAST_TICK=$(date +%s)
          log_event "resumed" ""
        fi
        ;;
      s|S)
        log_event "phase_skipped" "remaining=$REMAINING"
        if [[ "$PHASE" == "work" ]]; then
          if (( CYCLE % CYCLES_BEFORE_LONG_BREAK == 0 )); then
            set_phase "long_break"
          else
            set_phase "short_break"
          fi
        else
          CYCLE=$((CYCLE + 1))
          set_phase "work"
        fi
        ;;
      t|T)
        prompt_task
        ;;
      x|X)
        REMAINING=$TOTAL_SEC
        PAUSED=false
        LAST_TICK=$(date +%s)
        log_event "phase_reset" ""
        ;;
      q|Q)
        RUNNING=false
        ;;
    esac
  fi
done