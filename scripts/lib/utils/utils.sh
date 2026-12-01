#!/usr/bin/env bash
# utils.sh - Common utility functions for P4nda scripts

# Get current git branch
git_current_branch() {
    git branch --show-current 2>/dev/null || echo "main"
}

# Check if we're in a git repository
git_is_repo() {
    git rev-parse --git-dir >/dev/null 2>&1
}

# Bring in remote commits before committing or pushing local work. Run it
# after `git fetch`. Uncommitted edits are stashed around the rebase
# (autostash), so a dirty tree is fine. Stops the script when it cannot.
# Prints with the p4_* helpers, so source colors.sh before this file.
git_pull_rebase() {
  if ! git rev-parse --abbrev-ref '@{u}' >/dev/null 2>&1; then
    p4_warn "No upstream branch; skipping pull."
    return 0
  fi

  if [ "$(git rev-list --count 'HEAD..@{u}')" -eq 0 ]; then
    p4_success "Already up to date with remote."
    return 0
  fi

  p4_step "Pulling remote changes..."
  if ! git rebase --autostash '@{u}'; then
    # Unpushed local commits clash with the remote: go back to where we were.
    if [ -d "$(git rev-parse --git-path rebase-merge)" ] || [ -d "$(git rev-parse --git-path rebase-apply)" ]; then
      git rebase --abort || true
    fi
    p4_error "Pull failed; nothing was changed. Resolve by hand in $(pwd)"
    exit 1
  fi

  # The pull worked but re-applying the uncommitted edits did not.
  local conflicted
  conflicted=$(git diff --name-only --diff-filter=U)
  if [ -n "$conflicted" ]; then
    p4_error "Your uncommitted edits conflict with pulled changes in:"
    echo "$conflicted"
    p4_tip "Fix the conflict markers, then run it again. The original edits are also in 'git stash list'."
    exit 1
  fi
}

# ── Shared by the p4 tools ────────────────────────────────────────────────────
# These print with the p4_* helpers, so source colors.sh before this file.

# Stop with a message when any of the given commands is not installed.
#   p4_require yq fzf
p4_require() {
    local missing=() dep
    for dep in "$@"; do
        command -v "$dep" >/dev/null 2>&1 || missing+=("$dep")
    done
    if [ ${#missing[@]} -gt 0 ]; then
        p4_error "Missing required dependencies: ${missing[*]}"
        p4_tip "Install them and try again."
        exit 1
    fi
}

# Make sure a config file exists. When it does not, write the starter text
# given on stdin and return 1, so the caller can tell the user to edit it.
#   p4_config_init "$CONFIG_FILE" << 'TEMPLATE' || p4_tip "Edit it, then re-run."
#   ...
#   TEMPLATE
p4_config_init() {
    local file="$1"
    [ -f "$file" ] && return 0
    p4_warn "Config not found: $file"
    mkdir -p "$(dirname "$file")"
    cat > "$file"
    p4_success "Created a starter config: $file"
    return 1
}

# Load a KEY=value config file and export everything it sets.
p4_config_source() {
    set -a
    # shellcheck source=/dev/null
    source "$1"
    set +a
}

# Open a file in $EDITOR (nvim by default, vi when that is not installed).
p4_edit_file() {
    local file="$1" editor="${EDITOR:-nvim}"
    command -v "$editor" >/dev/null 2>&1 || editor="vi"
    mkdir -p "$(dirname "$file")"
    p4_info "Opening config with: $editor"
    "$editor" "$file"
}

# Print the path of kubectl, or nothing. The fixed paths come first because
# tmux runs the status-bar scripts with a short PATH.
p4_find_kubectl() {
    local p
    for p in "/opt/homebrew/bin/kubectl" "/usr/local/bin/kubectl" "$(command -v kubectl 2>/dev/null)"; do
        [[ -x "$p" ]] && echo "$p" && return
    done
}
