# ~/.config/zsh/user.zsh -- managed by the NixOS configuration.
#
# HyDE's conf.d/hyde/terminal.zsh reads this file before it loads anything,
# which makes it the place to switch HyDE's own loaders on or off. Plugins,
# prompt and everything interactive live in ~/.config/zsh/.zshrc instead.

# No oh-my-zsh: plugins come from the nix store and are sourced by .zshrc.
HYDE_ZSH_NO_PLUGINS=1
# Starship is started by .zshrc with this configuration's own settings.
unset HYDE_ZSH_PROMPT HYDE_ZSH_DEFER

# HyDE calls this right after reading this file. Same idea as its version,
# but with the dump kept in the cache, the slow security check done at most
# once a day, and a byte-compiled dump so later shells load it faster.
# `rebuild` deletes the dump, so completions of new packages show up at once.
_load_compinit() {
  setopt local_options extended_glob
  local dump=${XDG_CACHE_HOME:-$HOME/.cache}/zsh/zcompdump-$ZSH_VERSION
  autoload -Uz compinit
  if [[ -n $dump(#qN.mh-24) ]]; then
    compinit -C -d $dump
  else
    mkdir -p ${dump:h}
    compinit -i -d $dump
    touch $dump
    { zcompile -R -- $dump.zwc $dump } &!
  fi
  _comp_options+=(globdots)
}

# HyDE sources completions/*.zsh here; its hydectl.zsh runs `hydectl
# completion zsh` in every shell. Same files, but that one output is cached
# until the hydectl binary changes.
_load_completions() {
  local file cache=${XDG_CACHE_HOME:-$HOME/.cache}/zsh/hydectl-completion.zsh
  for file in $ZDOTDIR/completions/*.zsh(N); do
    [[ ${file:t} == hydectl.zsh ]] || source $file
  done
  if (( $+commands[hydectl] )); then
    if [[ ! -s $cache || $commands[hydectl] -nt $cache ]]; then
      mkdir -p ${cache:h}
      hydectl completion zsh >| $cache 2>/dev/null
    fi
    source $cache
    compdef _hydectl hydectl
  fi
}
