#!/usr/bin/env bash
# P4_DESC: Blog publisher — list posts, copy one from the vault to the blog repo and push
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/colors/colors.sh"
source "$SCRIPT_DIR/../lib/utils/utils.sh"

# Where posts are written (the vault) and where they are published from (the
# Hugo repo). Both hold one folder per post with an index.md inside.
VAULT_POSTS="${P4B_VAULT_POSTS:-$HOME/Documents/pf4/BoxBox/Blog/Posts}"
BLOG_REPO="${P4B_BLOG_REPO:-$HOME/Documents/pf4/54L1M.io}"
BLOG_POSTS_REL="content/posts"
BLOG_POSTS="$BLOG_REPO/$BLOG_POSTS_REL"

show_help() {
  p4_header "p4b - Blog Publisher"
  p4_info "Usage: p4b [command] [post] [options]"
  echo
  p4_title "Commands:"
  p4_cmd "p4b" "" "List posts (same as 'p4b ls')."
  p4_cmd "p4b ls" "" "List posts in the vault and the blog, with draft status and dates."
  p4_cmd "p4b publish" "[post]" "Copy a post from the vault to the blog repo, commit and push."
  p4_cmd "p4b pull" "[post]" "Copy a post from the blog repo back to the vault (after a fix made in the repo)."
  p4_cmd "p4b diff" "[post]" "Show how the vault copy differs from the blog copy."
  echo
  p4_title "Publish options:"
  p4_cmd "-d, --date" "<YYYY-MM-DD>" "Publish date. Default: today for a new post, unchanged for a live one."
  p4_cmd "--draft" "" "Push it as a draft (draft: true) instead of publishing."
  p4_cmd "-n, --no-push" "" "Copy and commit, but do not push."
  p4_cmd "-y, --yes" "" "Do not ask for confirmation."
  echo
  p4_title "Notes:"
  p4_example "A post is a folder with an index.md, e.g. 'Nix' or 'P4ndaLab/part-1-introduction'."
  p4_example "Without a post name, publish, pull and diff open an fzf picker."
  p4_example "pull takes -y too. It never deletes vault files, it only adds and overwrites."
  p4_example "The date and draft fields are set in the vault copy first, so both copies stay equal."
  echo
  p4_title "Paths:"
  p4_info "Vault posts: $(p4_highlight "$VAULT_POSTS")  (P4B_VAULT_POSTS)"
  p4_info "Blog repo:   $(p4_highlight "$BLOG_REPO")  (P4B_BLOG_REPO)"
}

check_dependencies() {
  p4_require yq rsync git
  [ -d "$VAULT_POSTS" ] || p4_die "Vault posts folder not found: $VAULT_POSTS"
  [ -d "$BLOG_POSTS" ] || p4_die "Blog posts folder not found: $BLOG_POSTS"
}

# Print every post under a posts root, as a path relative to it.
list_posts() {
  local root="$1"
  (cd "$root" && find . -name index.md -not -path '*/.*' | sed -e 's|^\./||' -e 's|/index\.md$||' | sort)
}

# Read one front matter field; prints nothing when the field is missing.
fm_get() {
  local file="$1" field="$2"
  yq --front-matter=extract ".${field} // \"\"" "$file" 2>/dev/null || true
}

is_draft() { [ "$(fm_get "$1" draft)" = "true" ]; }

# Set date and draft in a post's front matter, touching only those two lines.
# An empty date leaves the date as it is.
fm_set() {
  local file="$1" date="$2" draft="$3" tmp
  [ "$(head -n 1 "$file")" = "---" ] || p4_die "No YAML front matter in $file"
  tmp=$(mktemp)
  awk -v date="$date" -v draft="$draft" '
    NR == 1 { in_fm = 1; print; next }
    in_fm && /^---[[:space:]]*$/ {
      if (date != "" && !seen_date) print "date: " date
      if (draft == "true" && !seen_draft) print "draft: true"
      in_fm = 0; print; next
    }
    in_fm && /^date:/ {
      seen_date = 1
      if (date != "") print "date: " date; else print
      next
    }
    in_fm && /^draft:/ {
      seen_draft = 1
      if (draft == "true") print "draft: true"
      next
    }
    { print }
  ' "$file" > "$tmp"
  # Leave the file alone when nothing changed, so Obsidian Sync stays quiet.
  cmp -s "$tmp" "$file" || cat "$tmp" > "$file"
  rm -f "$tmp"
}

posts_differ() {
  ! diff -rq -x .DS_Store "$VAULT_POSTS/$1" "$BLOG_POSTS/$1" >/dev/null 2>&1
}

# Colour a table cell without breaking its width.
cell() {
  local color="$1" width="$2" text="$3"
  if p4_colors_enabled; then
    printf "%b%-${width}s%b" "$color" "$text" "$P4_RESET"
  else
    printf "%-${width}s" "$text"
  fi
}

cmd_list() {
  local posts post rows="" width=4
  posts=$( (list_posts "$VAULT_POSTS"; list_posts "$BLOG_POSTS") | sort -u)
  [ -n "$posts" ] || { p4_warn "No posts found."; return 0; }

  while IFS= read -r post; do
    [ ${#post} -gt "$width" ] && width=${#post}
    local v="$VAULT_POSTS/$post/index.md" b="$BLOG_POSTS/$post/index.md"
    local vault="-" blog="-" state date=""
    if [ -f "$v" ]; then
      date=$(fm_get "$v" date)
      vault="${date:-no date}"
      is_draft "$v" && vault="$vault draft"
    fi
    if [ -f "$b" ]; then
      date=$(fm_get "$b" date)
      blog="${date:-no date}"
      is_draft "$b" && blog="$blog draft"
    fi
    if [ ! -f "$b" ]; then state="vault only"
    elif [ ! -f "$v" ]; then state="blog only"
    elif posts_differ "$post"; then state="differs"
    else state="in sync"
    fi
    # Sort key: the blog date when there is one, else the vault date.
    rows+="${date:-0000}"$'\t'"$post"$'\t'"$vault"$'\t'"$blog"$'\t'"$state"$'\n'
  done <<< "$posts"

  p4_header "Blog posts"
  printf "%-${width}s  %-18s  %-18s  %s\n" "POST" "VAULT" "BLOG" "STATE"
  local key vault blog state
  while IFS=$'\t' read -r key post vault blog state; do
    [ -n "$post" ] || continue
    printf "%-${width}s  " "$post"
    local col
    for col in "$vault" "$blog"; do
      case "$col" in
        *draft) cell "$P4_YELLOW" 18 "$col" ;;
        -)      cell "$P4_DIM" 18 "$col" ;;
        *)      cell "$P4_GREEN" 18 "$col" ;;
      esac
      printf "  "
    done
    case "$state" in
      "in sync") cell "$P4_GREEN" 0 "$state" ;;
      differs)   cell "$P4_YELLOW" 0 "$state" ;;
      *)         cell "$P4_BLUE" 0 "$state" ;;
    esac
    echo
  done < <(printf '%s' "$rows" | sort -r)
}

# Use the given post name, or let the user pick one of the posts under root.
pick_post() {
  local root="$1" where="$2" post="$3"
  if [ -z "$post" ]; then
    command -v fzf >/dev/null 2>&1 || p4_die "Give a post name (fzf is not installed for the picker)."
    post=$(list_posts "$root" | fzf --height=40% --reverse --header="Select a post") || true
    [ -n "$post" ] || exit 1   # picker cancelled
  fi
  post="${post%/}"
  [ -f "$root/$post/index.md" ] || p4_die "No such post in the $where: $post"
  echo "$post"
}

cmd_diff() {
  local post
  post=$(pick_post "$VAULT_POSTS" vault "${1:-}")
  if [ ! -d "$BLOG_POSTS/$post" ]; then
    p4_info "$post is only in the vault."
  elif posts_differ "$post"; then
    git --no-pager diff --no-index -- "$BLOG_POSTS/$post" "$VAULT_POSTS/$post" || true
  else
    p4_success "$post is the same in the vault and the blog."
  fi
}

cmd_pull() {
  local post="" assume_yes=false
  while [[ $# -gt 0 ]]; do
    case $1 in
      -y|--yes) assume_yes=true; shift ;;
      -h|--help) show_help; exit 0 ;;
      -*) p4_die "Unknown option: $1" ;;
      *) [ -z "$post" ] || p4_die "Too many arguments. Expected a single post."; post="$1"; shift ;;
    esac
  done

  post=$(pick_post "$BLOG_POSTS" blog "$post")
  local src="$BLOG_POSTS/$post" dst="$VAULT_POSTS/$post"

  if [ -d "$dst" ] && ! posts_differ "$post"; then
    p4_success "$post is already the same in the vault and the blog."
    return 0
  fi

  p4_step "$(p4_highlight "$post"): blog → vault"
  if [ -d "$dst" ]; then
    # Say what is about to be overwritten or added.
    diff -rq -x .DS_Store "$dst" "$src" | sed -e "s|$VAULT_POSTS/|vault: |g" -e "s|$BLOG_POSTS/|blog: |g" || true
  else
    p4_info "New in the vault."
  fi
  if ! $assume_yes; then
    p4_confirm "Overwrite the vault copy?" || { p4_info "Cancelled. Nothing was changed."; exit 0; }
  fi

  mkdir -p "$dst"
  # No --delete: files that only exist in the vault are kept.
  rsync -a --exclude .DS_Store "$src/" "$dst/"

  if posts_differ "$post"; then
    p4_warn "Copied, but the vault folder has files the blog does not:"
    diff -rq -x .DS_Store "$dst" "$src" | sed -e "s|$VAULT_POSTS/|vault: |g" -e "s|$BLOG_POSTS/|blog: |g" || true
  else
    p4_success "$post in the vault now matches the blog."
  fi
}

cmd_publish() {
  local post="" date="" draft="false" push=true assume_yes=false
  while [[ $# -gt 0 ]]; do
    case $1 in
      -d|--date) [ $# -ge 2 ] || p4_die "$1 needs a date"; date="$2"; shift 2 ;;
      --draft) draft="true"; shift ;;
      -n|--no-push) push=false; shift ;;
      -y|--yes) assume_yes=true; shift ;;
      -h|--help) show_help; exit 0 ;;
      -*) p4_die "Unknown option: $1" ;;
      *) [ -z "$post" ] || p4_die "Too many arguments. Expected a single post."; post="$1"; shift ;;
    esac
  done
  if [ -n "$date" ] && [[ ! "$date" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
    p4_die "Date must look like YYYY-MM-DD, got: $date"
  fi

  post=$(pick_post "$VAULT_POSTS" vault "$post")
  local src="$VAULT_POSTS/$post" dst="$BLOG_POSTS/$post" rel="$BLOG_POSTS_REL/$post"

  cd "$BLOG_REPO"
  git rev-parse --is-inside-work-tree >/dev/null 2>&1 || p4_die "Not a git repository: $BLOG_REPO"

  # What is live right now decides the default date and the commit message.
  local live=false verb="publish"
  if [ -f "$dst/index.md" ] && ! is_draft "$dst/index.md"; then
    live=true
    verb="update"
  fi
  [ "$draft" = "true" ] && verb="draft"

  if [ -z "$date" ] && [ "$draft" = "false" ]; then
    if $live; then
      date=$(fm_get "$dst/index.md" date)   # already published: keep its date
    else
      date=$(date +%Y-%m-%d)                # going live now
    fi
  fi

  local branch
  branch=$(git rev-parse --abbrev-ref HEAD)
  p4_step "$(p4_highlight "$post"): vault → blog"
  p4_info "Date:   ${date:-unchanged ($(fm_get "$src/index.md" date))}"
  p4_info "Draft:  $draft"
  if $push; then p4_info "Push:   origin/$branch"; else p4_info "Push:   no"; fi
  if ! $assume_yes; then
    p4_confirm "Go ahead?" || { p4_info "Cancelled. Nothing was changed."; exit 0; }
  fi

  # Take in what the remote has first, so the push at the end is not refused.
  if $push; then
    p4_step "Fetching from remote..."
    git fetch --quiet origin
    git_pull_rebase
  fi

  fm_set "$src/index.md" "$date" "$draft"
  mkdir -p "$dst"
  rsync -a --delete --exclude .DS_Store "$src/" "$dst/"

  # Commit this post only; whatever else is changed in the repo stays as it is.
  git add -- "$rel"
  if git diff --cached --quiet -- "$rel"; then
    p4_success "The blog already has this version of $post."
  else
    git commit --quiet -m "content: $verb $post" -- "$rel"
    p4_success "Committed: content: $verb $post"
  fi

  $push || { p4_tip "Not pushed. Run 'git push' in $BLOG_REPO when ready."; return 0; }

  if git rev-parse --abbrev-ref '@{u}' >/dev/null 2>&1 \
     && [ "$(git rev-list --count '@{u}..HEAD')" -eq 0 ]; then
    p4_success "Nothing to push."
    return 0
  fi
  p4_step "Pushing to origin/$branch..."
  if ! git push origin "$branch"; then
    p4_error "Push failed. The commit is in $BLOG_REPO; push it from there."
    exit 1
  fi
  p4_success "Pushed. The Gitea runner builds and serves it from here."
}

main() {
  local cmd="${1:-ls}"
  [ $# -gt 0 ] && shift
  case "$cmd" in
    -h|--help|help) show_help ;;
    ls|list) check_dependencies; cmd_list ;;
    publish|pub) check_dependencies; cmd_publish "$@" ;;
    pull) check_dependencies; cmd_pull "$@" ;;
    diff) check_dependencies; cmd_diff "$@" ;;
    *) p4_error "Unknown command: $cmd"; show_help; exit 1 ;;
  esac
}

main "$@"
