#!/bin/sh
# App settings that live in macOS preferences rather than in a config file.
# Run once on a new machine; quit the apps first, or they may write their old
# values back when they quit.
set -eu

# Rex: the right Option key sends Alt, the left one types special characters
# (like Ghostty's `macos-option-as-alt = right`).
defaults write com.superlogical.rex Workspace.terminalOptionKeyBehavior -string rightActsAsAlt
