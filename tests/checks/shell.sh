# shellcheck shell=bash
# --- shell: zsh on top of HyDE, starship, fastfetch ---
H=/home/$U
Z=$H/.config/zsh

# The user-side HyDE files are this configuration's; HyDE's own stay copies.
for f in .zshrc user.zsh plugin.zsh prompt.zsh; do
  check "zsh-$f-managed" bash -c "[[ \$(realpath '$Z/$f') == /nix/store/* ]]"
done
check "zsh-hyde-env-copy" test -f "$Z/conf.d/hyde/env.zsh" -a ! -L "$Z/conf.d/hyde/env.zsh"
check "starship-config-managed" bash -c "[[ \$(realpath '$H/.config/starship/starship.toml') == /nix/store/* ]]"
check "fastfetch-config-managed" bash -c "[[ \$(realpath '$H/.config/fastfetch/config.jsonc') == /nix/store/* ]]"

# An interactive shell starts cleanly, with every piece loaded and no oh-my-zsh.
zsh_i() { asuser env TERM=xterm-kitty zsh -i -c "$1" </dev/null; }
# The first shell moves ~/.zsh_history to its new place (HyDE warns about it
# once) and builds the completion cache; measure the ones after it.
zsh_i exit >/dev/null 2>&1 || true
check "zsh-starts-silently" bash -c "[ -z \"\$( (cd / && sudo -u '$U' env HOME='$H' TERM=xterm-kitty \
  PATH=/etc/profiles/per-user/$U/bin:/run/current-system/sw/bin zsh -i -c exit) 2>&1 </dev/null)\" ]"
check "zsh-plugins-loaded" zsh_i '(( $+functions[fzf-tab-complete] && $+functions[_zsh_autosuggest_start] &&
  $+functions[_zsh_highlight] && $+functions[history-substring-search-up] ))'
check "zsh-tools-loaded" zsh_i '(( $+functions[__zoxide_z] && $+functions[_atuin_search] &&
  $+functions[_direnv_hook] && $+functions[prompt_starship_precmd] ))'
check "zsh-no-oh-my-zsh" zsh_i '(( ! $+functions[omz] ))'
check "zsh-history-settings" zsh_i '[[ $HISTSIZE -ge 100000 && $HISTFILE == */.local/state/zsh/history ]] && [[ -o share_history ]]'
check "zsh-aliases" zsh_i '[[ ${aliases[ls]} == eza* && ${aliases[up]} == update ]] && (( $+functions[rebuild] ))'

# Startup stays fast: best of five runs under 150 ms.
check "zsh-startup-fast" bash -c "best=999999; for i in 1 2 3 4 5; do
  s=\$(date +%s%N); (cd / && sudo -u '$U' env HOME='$H' TERM=xterm-kitty \
    PATH=/etc/profiles/per-user/$U/bin:/run/current-system/sw/bin zsh -i -c exit) </dev/null >/dev/null 2>&1
  t=\$(( (\$(date +%s%N) - s) / 1000000 )); (( t < best )) && best=\$t; done; (( best < 150 ))"

# The prompt renders and fastfetch reads its configuration (no quote module).
check "starship-prompt" asuser env STARSHIP_CONFIG="$H/.config/starship/starship.toml" starship prompt
check "fastfetch-config" asuser fastfetch --pipe --logo none -c "$H/.config/fastfetch/config.jsonc"
check "fastfetch-no-quotes" bash -c "! grep -q splash '$H/.config/fastfetch/config.jsonc'"

# Developer tools: nh for rebuilds, nix-direnv wired into direnv, atuin offline.
check "nh" asuser bash -lc "command -v nh"
check "nix-direnv" test -s "$H/.config/direnv/lib/hm-nix-direnv.sh"
check "atuin-no-sync" grep -q "auto_sync = false" "$H/.config/atuin/config.toml"
