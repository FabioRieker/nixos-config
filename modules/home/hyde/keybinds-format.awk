# Lays out HyDE's keybinding list (hint-hyprland.py --format rofi) for the
# keybind hint (SUPER+H): keys in a fixed-width column so every description
# starts at the same place, group titles in bold and not selectable, the
# box-drawing separator lines dropped. Each row keeps its original text
# (rofi returns it on Enter); only what is drawn changes, through the
# "display" row option.
function esc(s) {
  gsub(/&/, "\\&amp;", s); gsub(/</, "\\&lt;", s); gsub(/>/, "\\&gt;", s)
  return s
}
function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
{
  line[NR] = $0
  split($0, f, ":::")
  shown = f[1]
  if (shown ~ /^\xe2\x94\x81/ || trim(shown) == "") { kind[NR] = "skip"; next }
  if (index(shown, " >") > 0) {
    p = index(shown, " >")
    key[NR] = trim(substr(shown, 1, p - 1))
    desc[NR] = trim(substr(shown, p + 2))
    kind[NR] = "bind"
    if (length(key[NR]) > width) width = length(key[NR])
  } else {
    t = shown
    sub(/\[[^]]*\][ \t]*$/, "", t)        # "Apps  [Launcher]" -> "Apps"
    gsub(/[^ -~]/, "", t)                 # the Nerd Font arrow glyph
    title[NR] = trim(t)
    kind[NR] = (shown ~ /^ [^ ]/ && shown !~ /\[/) ? "group" : "sub"
  }
}
END {
  if (width > 26) width = 26
  for (i = 1; i <= NR; i++) {
    if (kind[i] == "skip") continue
    if (kind[i] == "bind") {
      k = key[i]
      while (length(k) < width) k = k " "
      shown = "<span font_family=\"JetBrainsMono Nerd Font Mono\">" esc(k) "</span>    " esc(desc[i])
      printf "%s\0display\x1f%s\n", line[i], shown
    } else if (kind[i] == "group") {
      printf "%s\0display\x1f<b><big>%s</big></b>\x1fnonselectable\x1ftrue\n", line[i], esc(title[i])
    } else {
      printf "%s\0display\x1f<b>%s</b>\x1fnonselectable\x1ftrue\n", line[i], esc(title[i])
    }
  }
}
