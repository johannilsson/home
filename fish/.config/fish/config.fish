if status is-interactive
    # pinentry needs a tty for GPG signing
    set -gx GPG_TTY (tty)
end

# Load local environment variables if file exists
if test -f ~/.config/fish/local.env
    for line in (grep -v '^\s*#' ~/.config/fish/local.env | grep -v '^\s*$')
        set -x (string split -m 1 '=' -- $line)
    end
end

set -gx EDITOR "nvim"
set -gx VISUAL "nvim"



#alias "ls= ls -G"
alias ll='ls -alF'
#alias la='ls -A'
alias l='ls -CF'

alias p="cd ~/projects"
alias dl="cd ~/Downloads"

