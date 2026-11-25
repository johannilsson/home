# Minimal bash setup: bash only hands over to fish.
# Secrets belong in untracked files, never here.

export PATH="$HOME/.bin:$PATH"
eval "$(/opt/homebrew/bin/brew shellenv)"
export PATH="$PATH:$HOME/go/bin"
[ -f "$HOME/.cargo/env" ] && . "$HOME/.cargo/env"

# Only replace shell with fish when interactive
case $- in
  *i*) exec fish ;;
esac
