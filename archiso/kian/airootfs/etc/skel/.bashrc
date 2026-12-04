# ~/.bashrc — Kian OS (user `kian`)

[[ $- != *i* ]] && return

alias ls='ls --color=auto'
alias ll='ls -alF --color=auto'
alias grep='grep --color=auto'
alias update='sudo pacman -Syu'
alias install='sudo pacman -S'

export EDITOR=nano
export VISUAL=nano

# Pretty prompt: starship (themed in ~/.config/starship.toml with the
# Nightscape palette) when installed; otherwise the classic Kian prompt.
if command -v starship >/dev/null 2>&1; then
    eval "$(starship init bash)"
else
    parse_git_branch() {
        git branch 2>/dev/null | sed -n 's/^\* \(.*\)/ (\1)/p'
    }
    PS1='\[\e[32m\]\u@kian-os\[\e[0m\]:\[\e[34m\]\w\[\e[0m\]\[\e[33m\]$(parse_git_branch)\[\e[0m\] \$ '
fi

# Real Bash completion (commands, paths, pacman, git, ...)
if [ -f /usr/share/bash-completion/bash_completion ]; then
    . /usr/share/bash-completion/bash_completion
fi
