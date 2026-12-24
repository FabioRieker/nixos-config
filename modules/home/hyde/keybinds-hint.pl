# Keybind hint (SUPER+H, HyDE's keybinds_hint.sh): the forge-keybinds theme,
# rows laid out by forge-format.awk (keys in one column, group titles not
# selectable, the first binding selected), a plain placeholder, a wider
# panel, the theme's own corners.
# Usage: perl -0pi keybinds-hint.pl keybinds_hint.sh
s{-theme-str "entry \{ placeholder: \\"\\t[^"]*?Keybindings \\";\}"}{-theme-str "entry { placeholder: \\"Search keybindings\\";}"} or die "placeholder";
s{\nselected=\$\(printf '%s\\n' "\$output" \| rofi}{\nkb_fmt() { printf '%s\\n' "\$output" | LC_ALL=C awk -f "\@forgeFormat\@"; }\nkb_first=\$(kb_fmt | grep -a -n -m1 -v nonselectable | cut -d: -f1)\nselected=\$(kb_fmt | rofi -selected-row "\$((\${kb_first:-1} - 1))"} or die "selected";
s{r_override="window \{\$r_height \$r_width border: \$\{hypr_width\}px; border-radius: \$\{wind_border\}px;\} entry \{border-radius: \$\{elem_border\}px;\} element \{border-radius: \$\{elem_border\}px;\} \$r_listview "}{r_override="window {\$r_height \$r_width}"} or die "override";
s{\$\{kb_hint_width:-35em\}}{\${kb_hint_width:-52em}} or die "width";
s{\$\{kb_hint_height:-35em\}}{\${kb_hint_height:-40em}} or die "height";
s{-theme "\$\{ROFI_KEYBIND_HINT_STYLE:-clipboard\}"}{-theme "\${ROFI_KEYBIND_HINT_STYLE:-\$HOME/.config/rofi/themes/forge-keybinds.rasi}"} or die "theme";
