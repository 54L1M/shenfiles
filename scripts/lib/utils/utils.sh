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
