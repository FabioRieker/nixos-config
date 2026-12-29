# ~/.config/zsh/.zshrc -- managed by the NixOS configuration.
#
# Load order of an interactive zsh on this machine:
#
#   ~/.zshenv                 HyDE: sets ZDOTDIR=~/.config/zsh
#     conf.d/00-hyde.zsh      HyDE: environment, then user.zsh, compinit,
#                             plugin.zsh and prompt.zsh (both no-ops here)
#                             and HyDE's helper functions (ffcd, ffe, ...)
#   /etc/zshrc                NixOS: history defaults, aliases, dircolors
#   this file                 everything below, so it has the last word
#
# Every plugin and init script comes from the nix store; nothing is cloned or
# generated at startup. Personal, unmanaged tweaks go in ~/.config/zsh/local.zsh.

[[ -o interactive ]] || return 0

# home-manager's session variables (JAVA_HOME, ANDROID_HOME, EDITOR, ~/.cargo/bin
# on PATH...): programs.zsh is off, so nothing else loads them.
hm_vars=/etc/profiles/per-user/$USER/etc/profile.d/hm-session-vars.sh
[[ -r $hm_vars ]] && source $hm_vars
unset hm_vars

# ----------------------------------------------------------------- options --

setopt auto_cd auto_pushd pushd_ignore_dups pushd_silent pushd_to_home
setopt interactive_comments no_beep no_flow_control
setopt complete_in_word always_to_end numeric_glob_sort
setopt long_list_jobs notify no_hup check_jobs

# Ctrl-W and Alt-Backspace stop at "/", "." and "-", like in an editor.
WORDCHARS='*?_[]~&;!#$%^(){}<>'

# ----------------------------------------------------------------- history --

# /etc/zshrc sets small limits and ~/.zsh_history; replace both.
HISTFILE=${XDG_STATE_HOME:-$HOME/.local/state}/zsh/history
[[ -d ${HISTFILE:h} ]] || mkdir -p ${HISTFILE:h}
# An old ~/.zsh_history is moved here (or merged, if both exist) and an empty
# one removed: while it exists, HyDE's terminal.zsh warns in every new shell.
if [[ -e $HOME/.zsh_history && ! -L $HOME/.zsh_history ]]; then
  if [[ ! -s $HOME/.zsh_history ]]; then
    rm -f $HOME/.zsh_history
  elif [[ ! -e $HISTFILE ]]; then
    mv $HOME/.zsh_history $HISTFILE
  else
    cat $HOME/.zsh_history >>$HISTFILE && rm -f $HOME/.zsh_history
  fi
fi
HISTSIZE=200000
SAVEHIST=100000

setopt extended_history       # timestamps and durations
setopt share_history          # every shell sees new lines at once
setopt hist_fcntl_lock        # safe concurrent writes
setopt hist_ignore_all_dups   # a repeated command replaces the older copy
setopt hist_save_no_dups hist_find_no_dups hist_expire_dups_first
setopt hist_ignore_space      # " cmd" stays out of history
setopt hist_reduce_blanks hist_verify

# -------------------------------------------------------------- completion --

# compinit already ran (user.zsh); this only shapes how results look.
zstyle ':completion:*' completer _extensions _complete _approximate
zstyle ':completion:*' use-cache on
zstyle ':completion:*' cache-path ${XDG_CACHE_HOME:-$HOME/.cache}/zsh/zcompcache
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}' 'r:|[._-]=* r:|=*' 'l:|=* r:|=*'
zstyle ':completion:*' list-colors ${(s.:.)LS_COLORS}
zstyle ':completion:*' group-name ''
zstyle ':completion:*' squeeze-slashes true
zstyle ':completion:*' special-dirs false
zstyle ':completion:*:descriptions' format '[%d]'
zstyle ':completion:*:messages' format '%d'
zstyle ':completion:*:warnings' format 'no matches for: %d'
zstyle ':completion:*:git-checkout:*' sort false
zstyle ':completion:*:*:*:*:processes' command 'ps -u $USER -o pid,user,comm -w'
zstyle ':completion:*' menu no # fzf-tab draws the menu

# fzf-tab: every completion menu is an fzf list with a preview where useful.
source @fzfTab@
zstyle ':fzf-tab:*' use-fzf-default-opts yes
zstyle ':fzf-tab:*' fzf-flags --height=50% --info=hidden
zstyle ':fzf-tab:*' switch-group '<' '>'
zstyle ':fzf-tab:*' prefix ''
zstyle ':fzf-tab:complete:*:*' fzf-preview '@preview@ ${realpath:-$word}'
zstyle ':fzf-tab:complete:(-command-|-parameter-|-brace-parameter-|export|unset|expand):*' \
  fzf-preview 'print -r -- ${(P)word}'
zstyle ':fzf-tab:complete:(kill|ps):argument-rest' fzf-preview 'ps --pid=$word -o cmd --no-headers -w -w'
zstyle ':fzf-tab:complete:(kill|ps):argument-rest' fzf-flags --preview-window=down:3:wrap
zstyle ':fzf-tab:complete:systemctl-*:*' fzf-preview 'SYSTEMD_COLORS=1 systemctl status -- $word'
zstyle ':fzf-tab:complete:git-(add|diff|restore):*' fzf-preview 'git diff --color=always -- $word'
zstyle ':fzf-tab:complete:git-log:*' fzf-preview 'git log --color=always --oneline --graph $word'
zstyle ':fzf-tab:complete:git-show:*' fzf-preview 'git show --color=always $word'
zstyle ':fzf-tab:complete:git-checkout:*' fzf-preview \
  'git log --color=always --oneline --graph -20 $word 2>/dev/null || git diff --color=always -- $word'
zstyle ':fzf-tab:complete:(-command-|man|nix):*' fzf-preview ''

# ------------------------------------------------------------------- fzf --

# ANSI colour names only, so the palette follows the terminal, which HyDE's
# wallbash recolours with every theme and wallpaper.
export FZF_DEFAULT_OPTS="--height=60% --layout=reverse --border=rounded --margin=0,1 \
--info=inline-right --prompt='❯ ' --pointer='▌' --marker='▏' --separator='─' \
--scrollbar='│' --preview-window=right,55%,border-left \
--color=fg:-1,bg:-1,hl:blue:bold,fg+:-1:bold,bg+:-1,hl+:blue:bold \
--color=info:bright-black,prompt:blue,pointer:magenta,marker:green,spinner:magenta \
--color=header:cyan,border:bright-black,separator:bright-black,scrollbar:bright-black \
--color=gutter:-1,query:-1:regular,label:bright-black \
--bind=ctrl-/:toggle-preview,ctrl-u:preview-half-page-up,ctrl-d:preview-half-page-down"
export FZF_DEFAULT_COMMAND='fd --type f --hidden --follow --exclude .git'
export FZF_CTRL_T_COMMAND=$FZF_DEFAULT_COMMAND
export FZF_CTRL_T_OPTS="--preview='@preview@ {}'"
export FZF_ALT_C_COMMAND='fd --type d --hidden --follow --exclude .git'
export FZF_ALT_C_OPTS="--preview='eza --tree --level=2 --color=always --icons=always {}'"

# Ctrl-T pastes a file, Alt-C enters a directory. Ctrl-R is atuin's (below).
# (Only on a terminal: without one the script fails restoring its options.)
[[ -t 0 ]] && source @fzfBindings@

# ------------------------------------------------------------ keybindings --

bindkey -e # emacs keys; `vi-mode` (below) switches to vi keys

zmodload zsh/terminfo
typeset -gA key=(
  Home "${terminfo[khome]}" End "${terminfo[kend]}" Insert "${terminfo[kich1]}"
  Delete "${terminfo[kdch1]}" PageUp "${terminfo[kpp]}" PageDown "${terminfo[knp]}"
  Up "${terminfo[kcuu1]}" Down "${terminfo[kcud1]}" ShiftTab "${terminfo[kcbt]}"
)

# The terminal sends these keys as escape sequences only in application mode.
if (( ${+terminfo[smkx]} && ${+terminfo[rmkx]} )); then
  zle-line-init() { echoti smkx }
  zle-line-finish() { echoti rmkx }
  zle -N zle-line-init
  zle -N zle-line-finish
fi

bindkey -- ${key[Home]:-'^[[H'} beginning-of-line
bindkey -- ${key[End]:-'^[[F'} end-of-line
bindkey -- ${key[Insert]:-'^[[2~'} overwrite-mode
bindkey -- ${key[Delete]:-'^[[3~'} delete-char
bindkey -- ${key[PageUp]:-'^[[5~'} beginning-of-buffer-or-history
bindkey -- ${key[PageDown]:-'^[[6~'} end-of-buffer-or-history
bindkey -- ${key[ShiftTab]:-'^[[Z'} reverse-menu-complete
bindkey '^[[1;5D' backward-word         # Ctrl-Left
bindkey '^[[1;5C' forward-word          # Ctrl-Right
bindkey '^H' backward-kill-word         # Ctrl-Backspace
bindkey '^[[3;5~' kill-word             # Ctrl-Delete
bindkey '^U' backward-kill-line
bindkey '^Z' undo

# Ctrl-X Ctrl-E: edit the command line in $EDITOR.
autoload -Uz edit-command-line
zle -N edit-command-line
bindkey '^X^E' edit-command-line

# Esc Esc: put "sudo " in front of the line (or of the last command).
_forge_sudo() {
  [[ -z $BUFFER ]] && LBUFFER=${history[$((HISTCMD - 1))]}
  if [[ $BUFFER == sudo\ * ]]; then
    LBUFFER=${LBUFFER#sudo }
  else
    LBUFFER="sudo $LBUFFER"
  fi
}
zle -N _forge_sudo
bindkey '^[^[' _forge_sudo

# Optional vi keys for this shell: run `vi-mode`, or put it in local.zsh.
vi-mode() {
  bindkey -v
  export KEYTIMEOUT=1
  bindkey -M viins '^?' backward-delete-char '^H' backward-kill-word
  bindkey -M viins '^A' beginning-of-line '^E' end-of-line '^ ' autosuggest-accept
  bindkey -M vicmd 'k' history-substring-search-up 'j' history-substring-search-down
  bindkey -M vicmd 'v' edit-command-line
  bindkey -M viins '^R' atuin-search-viins
  print -P '%F{8}vi keys on; `bindkey -e` goes back%f'
}

# ---------------------------------------------------------------- plugins --

ZSH_AUTOSUGGEST_STRATEGY=(history completion)
ZSH_AUTOSUGGEST_BUFFER_MAX_SIZE=40
ZSH_AUTOSUGGEST_MANUAL_REBIND=1 # no rebinding at every prompt
ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE='fg=8'
source @autosuggestions@
bindkey '^ ' autosuggest-accept # Ctrl-Space takes the whole suggestion

# The highlighter keeps its theme state in the cache, not in its store path.
typeset -g FAST_WORK_DIR=${XDG_CACHE_HOME:-$HOME/.cache}/fsh
[[ -d $FAST_WORK_DIR ]] || mkdir -p $FAST_WORK_DIR
source @syntaxHighlighting@

# Up/Down search history for lines starting with what is already typed.
HISTORY_SUBSTRING_SEARCH_PREFIXED=1
HISTORY_SUBSTRING_SEARCH_ENSURE_UNIQUE=1
HISTORY_SUBSTRING_SEARCH_HIGHLIGHT_FOUND='fg=blue,bold'
HISTORY_SUBSTRING_SEARCH_HIGHLIGHT_NOT_FOUND='fg=red,bold'
source @substringSearch@
bindkey -- ${key[Up]:-'^[[A'} history-substring-search-up
bindkey -- ${key[Down]:-'^[[B'} history-substring-search-down
bindkey '^[[A' history-substring-search-up
bindkey '^[[B' history-substring-search-down

# zoxide (z, zi), atuin (Ctrl-R, local only), direnv and the prompt. Their
# init scripts are generated when the configuration is built. atuin's would
# run `atuin uuid` for a session id; the kernel hands one out without a fork.
if [[ -z $ATUIN_SESSION || $ATUIN_SHLVL != $SHLVL ]]; then
  export ATUIN_SESSION=${$(</proc/sys/kernel/random/uuid)//-} ATUIN_SHLVL=$SHLVL
fi
source @inits@
# atuin adds itself as a suggestion source, one process per keystroke; zsh's
# own history is just as good for that and costs nothing.
ZSH_AUTOSUGGEST_STRATEGY=(history completion)

# ----------------------------------------------------------- environment --

export STARSHIP_CONFIG=${XDG_CONFIG_HOME:-$HOME/.config}/starship/starship.toml
export STARSHIP_CACHE=${XDG_CACHE_HOME:-$HOME/.cache}/starship
export BAT_THEME=ansi # follows the terminal palette, like everything else
export MANPAGER="sh -c 'col -bx | bat -l man -p'"
export MANROFFOPT=-c
export LESS='-R --mouse --wheel-lines=3 -F'
export NH_FLAKE=/etc/nixos
# `nh os` builds from a plain path, so the untracked local/ modules are seen
export NH_OS_FLAKE="path:${${:-/etc/nixos}:A}"
export DIRENV_LOG_FORMAT=$'\e[90mdirenv: %s\e[0m'

# ---------------------------------------------------------------- aliases --

# Replaces HyDE's Arch package manager aliases and NixOS' default ls ones.
unalias in un up pl pa fastfetch l ll ls 2>/dev/null

alias ls='eza --group-directories-first --icons=auto'
alias l='ls -lh --git --time-style=relative'
alias ll='ls -lah --git --time-style=relative'
alias la='ls -a'
alias lt='ls --tree --level=2'
alias tree='eza --tree --icons=auto'

alias v='nvim' vi='nvim' vim='nvim'
alias grep='grep --color=auto' diff='diff --color=auto' ip='ip -color=auto'
alias df='duf' du='du -h' free='free -h'
alias reload='exec zsh'
alias path='print -l ${(s.:.)PATH}'

alias g='git'
alias gs='git status --short --branch'
alias ga='git add' gaa='git add --all' gap='git add --patch'
alias gc='git commit' gca='git commit --amend' gcm='git commit -m'
alias gd='git diff' gds='git diff --staged'
alias gl='git log --graph --pretty="%C(yellow)%h%C(reset) %s %C(bright black)%cr · %an%C(auto)%d"'
alias gp='git push' gpf='git push --force-with-lease' gpl='git pull --rebase'
alias gsw='git switch' gb='git branch' gst='git stash' gsp='git stash pop'

# ------------------------------------------------------------- NixOS helpers --
# /etc/nixos links to the configuration repository; nh builds, and in a
# terminal forge-rebuild frames it: a logo, then what changed, in Spanish.

# Rebuild and switch now (extra arguments go to nh, e.g. --dry).
rebuild() { forge-rebuild switch "$@" && _forge_fresh_completions }
# Rebuild for the next boot only, or try it until the next reboot.
rebuild-boot() { forge-rebuild boot "$@" && _forge_fresh_completions }
rebuild-test() { forge-rebuild test "$@" && _forge_fresh_completions }
# Update every flake input, then rebuild and switch.
update() { forge-rebuild switch --update "$@" && _forge_fresh_completions }
# Delete old generations (keeps the last 5 and anything from the last week).
cleanup() { nh clean all --keep 5 --keep-since 7d "$@" }
# Use packages without installing them: `nsh ripgrep jq`, `nrun cowsay hi`.
nsh() { nix shell ${@/#/nixpkgs#} }
nrun() { nix run nixpkgs#$1 -- ${@:2} }
alias nsearch='nh search'
alias up='update'

_forge_fresh_completions() {
  rm -f ${XDG_CACHE_HOME:-$HOME/.cache}/zsh/zcompdump-*(N)
}

# A missing command: say so, and how to get it for this shell.
command_not_found_handler() {
  print -P "%F{red}zsh%f: command not found: %B${1}%b" >&2
  print -P "%F{8}  try it without installing: %fnsh <package>%F{8} or %fnsearch ${1}" >&2
  return 127
}

# A program that turns on kitty's extended keyboard reporting and exits
# without turning it off (a crashed TUI, an interrupted editor) leaves key
# codes such as "3;9u" printed at the prompt when a modifier is held. Reset it
# before every prompt.
if [[ -n $KITTY_WINDOW_ID ]]; then
  _forge_reset_keys() { print -n '\e[=0;1u' }
  autoload -Uz add-zsh-hook
  add-zsh-hook precmd _forge_reset_keys
fi

# ----------------------------------------------------------------- local --

[[ -r $ZDOTDIR/local.zsh ]] && source $ZDOTDIR/local.zsh

# System summary sized to the window: the full one (large logo, bars) when
# there is room, a compact one (a small square of the wallpaper, ten lines)
# in a medium kitty window, and five plain lines otherwise (a narrow or short
# window such as the drop-down, or a terminal without kitty's images).
_forge_fetch() {
  local c=${COLUMNS:-80} l=${LINES:-24} d=${XDG_CONFIG_HOME:-$HOME/.config}/fastfetch
  if (( c >= 100 && l >= 22 )); then
    command fastfetch "$@"
  elif (( c >= 70 && l >= 13 )) && [[ -n $KITTY_WINDOW_ID && -r $HOME/.cache/hyde/wall.sqre ]]; then
    command fastfetch -c "$d/compact.jsonc" "$@"
  else
    command fastfetch -c "$d/minimal.jsonc" "$@"
  fi
}
alias fastfetch=_forge_fetch

# Shown in a fresh terminal window; not in nested or scripted shells.
if [[ -z $ZSH_EXECUTION_STRING && -n $KITTY_PID && $PPID == $KITTY_PID ]]; then
  _forge_fetch
fi
