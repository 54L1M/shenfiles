#!/usr/bin/env bash

# tmux-menus.sh - Centralized handler for Tmux popups and menus
# Usage: ./menus.sh [command]

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOTFILES_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
CMD_DIR="$(cd "$SCRIPT_DIR/../libexec" && pwd)"
source "$SCRIPT_DIR/../lib/colors/colors.sh"

SELF="$SCRIPT_DIR/menus.sh"
P4M_CONFIG="$HOME/.config/p4/p4m.yaml"
PINS_FILE="$HOME/.config/p4/pinned-sessions"

CMD="$1"

# fzf --color string using oshen palette
FZF_COLORS="bg+:${P4_OSHEN_MANTLE},bg:${P4_OSHEN_BASE},spinner:${P4_OSHEN_TEAL},hl:${P4_OSHEN_RED},fg:${P4_OSHEN_TEXT},header:${P4_OSHEN_TEAL},info:${P4_OSHEN_AMBER},pointer:${P4_OSHEN_PEACH},marker:${P4_OSHEN_PEACH},fg+:${P4_OSHEN_TEXT},prompt:${P4_OSHEN_AMBER},hl+:${P4_OSHEN_RED}"

case "$CMD" in
  # ---------------------------------------------------------------------------
  # manager — the unified hub. One popup, choose what to do.
  #   The Environment entry pins TMUX_PANE=#{pane_id} (the pane the menu was
  #   opened from) so p4e sources the profile into that pane, not the popup.
  # ---------------------------------------------------------------------------
  manager)
    tmux display-menu -T "#[align=centre,fg=${P4_OSHEN_PEACH}]  p4 Manager  " -x C -y C \
      "Session Manager"  s  "display-popup -E -w 60% -h 60% -T '#[align=centre,fg=${P4_OSHEN_PEACH}] Sessions ' 'bash $SELF session_manager'" \
      "Window Manager"   w  "display-popup -E -w 70% -h 70% -T '#[align=centre,fg=${P4_OSHEN_PEACH}] Windows ' 'bash $SELF window_manager'" \
      "" \
      "Start SQL Proxy"  p  "display-popup -E -w 40% -h 40% -T '#[align=centre,fg=${P4_OSHEN_PEACH}] Start Proxy ' 'bash $CMD_DIR/p4p.sh start'" \
      "Stop SQL Proxy"   x  "display-popup -E -w 40% -h 40% -T '#[align=centre,fg=${P4_OSHEN_PEACH}] Stop Proxy ' 'bash $CMD_DIR/p4p.sh stop'" \
      "K8s Context"      k  "display-popup -E -w 50% -h 50% -T '#[align=centre,fg=${P4_OSHEN_PEACH}] K8s Context ' 'bash $CMD_DIR/p4k.sh ctx'" \
      "K8s Pods"         o  "display-popup -E -w 80% -h 80% -T '#[align=centre,fg=${P4_OSHEN_PEACH}] K8s Pods ' 'bash $CMD_DIR/p4k.sh pods'" \
      "GCloud Project"   g  "display-popup -E -w 40% -h 40% -T '#[align=centre,fg=${P4_OSHEN_PEACH}] GCloud Project ' 'bash $CMD_DIR/p4g.sh proj'" \
      "Environment"      e  "display-popup -E -w 50% -h 60% -T '#[align=centre,fg=${P4_OSHEN_PEACH}] Environment ' 'TMUX_PANE=#{pane_id} bash $CMD_DIR/p4e.sh switch'" \
      "" \
      "Logs"             l  "display-popup -E -w 70% -h 70% -T '#[align=centre,fg=${P4_OSHEN_PEACH}] Logs ' 'bash $CMD_DIR/p4l.sh'" \
      "Dotfiles"         d  "run-shell 'bash $SELF dotfiles_menu'" \
      "" \
      "Exit"             q  ""
    ;;

  # ---------------------------------------------------------------------------
  # session_manager — switch, launch (from p4m layout), kill, or create.
  #   enter : open (switch if running, else create from p4m layout)
  #   C-p   : toggle pin (pinned sessions always sort to the top)
  #   C-x   : kill the highlighted session
  #   C-n   : create a new empty session (prompts for name)
  # ---------------------------------------------------------------------------
  session_manager)
    selection=$(bash "$SELF" session_list | \
      fzf --reverse --ansi \
        --delimiter='\t' --with-nth=2 \
        --header $'enter: open   C-p: pin\nC-x: kill     C-n: new' \
        --preview "bash $SELF session_preview {3}" \
        --preview-window 'right:55%' \
        --color="$FZF_COLORS" \
        --bind "ctrl-p:execute-silent(bash $SELF toggle_pin {3})+reload(bash $SELF session_list)" \
        --bind "ctrl-x:execute-silent(tmux kill-session -t {3})+reload(bash $SELF session_list)" \
        --bind "ctrl-n:execute(bash $SELF new_session)+abort")

    [ -z "$selection" ] && exit 0

    kind=$(printf '%s' "$selection" | cut -f1)
    name=$(printf '%s' "$selection" | cut -f3)
    [ -z "$name" ] && exit 0

    case "$kind" in
      run)
        tmux switch-client -t "$name"
        ;;
      new)
        # p4m creates the layout and switches to it
        bash "$CMD_DIR/p4m.sh" "$name"
        ;;
    esac
    ;;

  # ---------------------------------------------------------------------------
  # session_list — emit combined entries (internal; consumed by fzf).
  #   columns (tab-delimited): kind <TAB> display <TAB> name
  #   kind = run  -> a live tmux session
  #   kind = new  -> a p4m layout that is not currently running
  #   Pinned sessions (one name per line in $PINS_FILE) sort to the top and
  #   carry an amber pin marker. Ranks: 0 pinned live, 1 pinned layout,
  #   2 live, 3 layout — a stable sort keeps tmux/config order within a rank.
  # ---------------------------------------------------------------------------
  session_list)
    current=$(tmux display-message -p '#S' 2>/dev/null)
    active=$(tmux list-sessions -F '#{session_name}' 2>/dev/null)
    pins=""
    [ -f "$PINS_FILE" ] && pins=$(cat "$PINS_FILE")

    {
      # Live sessions (skip the current one — nothing to switch to)
      while IFS= read -r name; do
        [ -z "$name" ] && continue
        [ "$name" = "$current" ] && continue
        if grep -qxF "$name" <<< "$pins"; then
          printf '0\trun\t%b󰐃 %b● %s%b\t%s\n' "$P4_YELLOW" "$P4_GREEN" "$name" "$P4_RESET" "$name"
        else
          printf '2\trun\t%b● %s%b\t%s\n' "$P4_GREEN" "$name" "$P4_RESET" "$name"
        fi
      done <<< "$active"

      # p4m layouts that are not already running
      if [ -f "$P4M_CONFIG" ]; then
        while IFS= read -r name; do
          [ -z "$name" ] && continue
          grep -qxF "$name" <<< "$active" && continue
          if grep -qxF "$name" <<< "$pins"; then
            printf '1\tnew\t%b󰐃 %b○ %s%b\t%s\n' "$P4_YELLOW" "$P4_MAGENTA" "$name" "$P4_RESET" "$name"
          else
            printf '3\tnew\t%b○ %s%b\t%s\n' "$P4_MAGENTA" "$name" "$P4_RESET" "$name"
          fi
        done < <(yq eval 'keys | .[]' "$P4M_CONFIG" 2>/dev/null | grep -v '^x-')
      fi
    } | sort -s -t$'\t' -k1,1n | cut -f2-
    ;;

  # ---------------------------------------------------------------------------
  # toggle_pin <name> — add/remove a session from the pinned list (internal).
  # ---------------------------------------------------------------------------
  toggle_pin)
    name="$2"
    [ -z "$name" ] && exit 0
    mkdir -p "$(dirname "$PINS_FILE")"
    touch "$PINS_FILE"
    if grep -qxF "$name" "$PINS_FILE"; then
      # grep -v exits 1 when nothing remains — still a successful filter
      grep -vxF "$name" "$PINS_FILE" > "${PINS_FILE}.tmp" || true
      mv "${PINS_FILE}.tmp" "$PINS_FILE"
    else
      printf '%s\n' "$name" >> "$PINS_FILE"
    fi
    ;;

  # ---------------------------------------------------------------------------
  # session_preview <name> — fzf preview pane (internal).
  # ---------------------------------------------------------------------------
  session_preview)
    name="$2"
    [ -z "$name" ] && exit 0

    if tmux has-session -t "$name" 2>/dev/null; then
      echo "live session"
      echo
      # Highlight the active window with a green ▶ marker
      win_fmt=$'#{window_index}\t#{window_name}\t#{window_active}\t#{window_panes}'
      while IFS=$'\t' read -r idx wname wactive wpanes; do
        [ -z "$idx" ] && continue
        panes=""
        [ "$wpanes" -gt 1 ] 2>/dev/null && panes=" [${wpanes} panes]"
        if [ "$wactive" = "1" ]; then
          printf '%b▶ %s: %s%s%b\n' "$P4_GREEN" "$idx" "$wname" "$panes" "$P4_RESET"
        else
          printf '  %s: %s%s\n' "$idx" "$wname" "$panes"
        fi
      done < <(tmux list-windows -t "$name" -F "$win_fmt")

      # Capture the active window's active pane so the preview shows live content
      active_win=$(tmux display-message -p -t "$name" '#{window_index}: #{window_name}' 2>/dev/null)
      echo
      printf '%b── %s ──%b\n' "$P4_GREEN" "$active_win" "$P4_RESET"
      tmux capture-pane -e -p -t "$name"
    elif [ -f "$P4M_CONFIG" ]; then
      local_path=$(yq eval "explode(.) | .${name}.path // \"\"" "$P4M_CONFIG" 2>/dev/null)
      echo "p4m layout"
      echo
      echo "path: ${local_path}"
      echo "windows:"
      yq eval "explode(.) | .${name}.windows[].name // \"\"" "$P4M_CONFIG" 2>/dev/null | sed 's/^/  - /'
    fi
    ;;

  # ---------------------------------------------------------------------------
  # new_session — create an empty, ad-hoc session. Prompts for a name and a
  # start directory (defaults to the pane the popup was opened from; editable,
  # tab-completable, ~ expands).
  # ---------------------------------------------------------------------------
  new_session)
    default_dir=$(tmux display-message -p '#{pane_current_path}' 2>/dev/null)
    [ -d "$default_dir" ] || default_dir="$PWD"

    read -r -p "Session name: " name
    [ -z "$name" ] && exit 0

    read -r -e -i "$default_dir" -p "Directory: " dir
    dir="${dir/#\~/$HOME}"
    [ -z "$dir" ] && dir="$default_dir"

    if [ ! -d "$dir" ]; then
      p4_error "Not a directory: $dir"
      sleep 1
      exit 1
    fi

    tmux new-session -d -s "$name" -c "$dir" && tmux switch-client -t "$name"
    ;;

  # ---------------------------------------------------------------------------
  # window_manager — a floated prefix+w: switch, kill, or create windows in the
  # current session. The preview shows each window's live pane content.
  #   enter : switch to the highlighted window
  #   C-x   : kill the highlighted window
  #   C-n   : create a new window (prompts for name)
  # ---------------------------------------------------------------------------
  window_manager)
    selection=$(bash "$SELF" window_list | \
      fzf --reverse --ansi \
        --delimiter='\t' --with-nth=1 \
        --header 'enter: switch   C-x: kill   C-n: new' \
        --preview "bash $SELF window_preview {2}" \
        --preview-window 'right:60%' \
        --color="$FZF_COLORS" \
        --bind "ctrl-x:execute-silent(tmux kill-window -t {2})+reload(bash $SELF window_list)" \
        --bind "ctrl-n:execute(bash $SELF new_window)+abort")

    [ -z "$selection" ] && exit 0

    wid=$(printf '%s' "$selection" | cut -f2)
    [ -z "$wid" ] && exit 0

    tmux select-window -t "$wid"
    ;;

  # ---------------------------------------------------------------------------
  # window_list — emit windows of the current session (internal; fzf-consumed).
  #   columns (tab-delimited): display <TAB> window_id
  #   active window is marked with a green ●, others with a magenta ○.
  # ---------------------------------------------------------------------------
  window_list)
    win_fmt=$'#{window_id}\t#{window_index}\t#{window_name}\t#{window_active}\t#{window_panes}'
    while IFS=$'\t' read -r wid widx wname wactive wpanes; do
      [ -z "$wid" ] && continue
      if [ "$wactive" = "1" ]; then
        marker="●"; color="$P4_GREEN"
      else
        marker="○"; color="$P4_MAGENTA"
      fi
      panes=""
      [ "$wpanes" -gt 1 ] 2>/dev/null && panes=" [${wpanes} panes]"
      printf '%b%s %s: %s%s%b\t%s\n' "$color" "$marker" "$widx" "$wname" "$panes" "$P4_RESET" "$wid"
    done < <(tmux list-windows -F "$win_fmt")
    ;;

  # ---------------------------------------------------------------------------
  # window_preview <window_id> — fzf preview pane (internal). Captures the live
  # content of each pane in the window, so it mirrors the window's real state.
  # ---------------------------------------------------------------------------
  window_preview)
    wid="$2"
    [ -z "$wid" ] && exit 0

    pane_fmt=$'#{pane_id}\t#{pane_index}\t#{pane_current_command}\t#{pane_active}\t#{pane_width}x#{pane_height}'
    while IFS=$'\t' read -r pid pidx pcmd pactive psize; do
      [ -z "$pid" ] && continue
      if [ "$pactive" = "1" ]; then
        printf '%b── pane %s · %s · %s ──%b\n' "$P4_GREEN" "$pidx" "$pcmd" "$psize" "$P4_RESET"
      else
        printf '%b── pane %s · %s · %s ──%b\n' "$P4_DIM" "$pidx" "$pcmd" "$psize" "$P4_RESET"
      fi
      # -e keeps colours so the preview matches what the pane really shows
      tmux capture-pane -e -p -t "$pid"
      echo
    done < <(tmux list-panes -t "$wid" -F "$pane_fmt")
    ;;

  # ---------------------------------------------------------------------------
  # new_window — create a window in the current session (prompts for a name).
  # ---------------------------------------------------------------------------
  new_window)
    bash -i -c "read -p \"Window name: \" name; if [ -n \"\$name\" ]; then tmux new-window -n \"\$name\"; fi"
    ;;

  # ---------------------------------------------------------------------------
  # dotfiles_menu — quick-edit dotfiles.
  # ---------------------------------------------------------------------------
  dotfiles_menu)
    tmux display-menu -T "#[align=centre,fg=${P4_OSHEN_PEACH}]    Dotfiles    " -x C -y C \
      ".zshrc"      z  "display-popup -d \"$HOME/.config/zsh/\" -E 'nvim $HOME/.config/zsh/.zshrc'" \
      "nix"         n  "display-popup -d \"$DOTFILES_DIR/nix/\" -E 'nvim $DOTFILES_DIR/nix/'" \
      "scripts"     s  "display-popup -d \"$DOTFILES_DIR/scripts/\" -E 'nvim $DOTFILES_DIR/scripts/'" \
      "tmux config" t  "display-popup -d \"$DOTFILES_DIR/tmux/\" -E 'nvim $DOTFILES_DIR/tmux/tmux.conf'" \
      "exit"        q  ""
    ;;

  *)
    echo "Usage: $0 {manager|session_manager|session_list|session_preview|toggle_pin|new_session|window_manager|window_list|window_preview|new_window|dotfiles_menu}"
    exit 1
    ;;
esac
