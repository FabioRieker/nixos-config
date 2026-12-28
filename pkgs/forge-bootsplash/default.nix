# The boot splash (Plymouth): the "ElSeto" logo gathers out of drifting dust,
# as in the screensaver's "disolver" scene, then holds with a slow glow until
# the login screen. The frames are drawn here, at build time, by the
# screensaver itself (pkgs/forge-screensaver, `record`), so the splash always
# matches it; the script theme only plays them back (elseto.script).
#
# There is no wallpaper palette at boot, so the colours are fixed: the amber
# of the screensaver's logo previews on a near-black background (palette.conf,
# in the format of the terminal theme the screensaver reads).
{
  lib,
  runCommand,
  imagemagick,
  forge-screensaver,
  logo ? "pirata", # one of `forge-screensaver-run logos`; reads well large
  seed ? 7,
}:

let
  # the dust drifts in from 2 s, the letters are whole by 9 s; drawn every
  # 0.1 s and played at 20 frames a second, the entrance takes 3.5 s
  from = 2.0;
  frames = 71;
  step = 0.1;
in
runCommand "plymouth-theme-elseto"
  {
    nativeBuildInputs = [
      forge-screensaver
      imagemagick
    ];
    passthru = { inherit frames; };
    meta.description = "Plymouth theme: the ElSeto logo forming out of dust";
  }
  ''
    dir=$out/share/plymouth/themes/elseto
    mkdir -p $dir raw
    export FORGE_SCREENSAVER_THEME=${./palette.conf}
    # 84 x 22 cells at 20 px: the logo about 1000 px wide
    for i in $(seq 0 ${toString (frames - 1)}); do
      t=$(awk -v i=$i 'BEGIN { printf "%.2f", ${toString from} + i * ${toString step} }')
      forge-screensaver-run record raw/$i.png --effect disolver --logo ${logo} --logo-only \
        --seed ${toString seed} --cols 84 --rows 22 --font-px 20 --at $t
    done
    last=raw/${toString (frames - 1)}.png
    # background: the colour the screensaver painted behind the letters
    bg=$(magick $last -format '%[fx:int(255*p{0,0}.r)] %[fx:int(255*p{0,0}.g)] %[fx:int(255*p{0,0}.b)]' info:)
    rgb=$(awk -v c="$bg" 'BEGIN { split(c, v, " "); printf "%.4f, %.4f, %.4f", v[1] / 255, v[2] / 255, v[3] / 255 }')
    hex=$(awk -v c="$bg" 'BEGIN { split(c, v, " "); printf "0x%02x%02x%02x", v[1], v[2], v[3] }')
    bghex=$(awk -v c="$bg" 'BEGIN { split(c, v, " "); printf "#%02x%02x%02x", v[1], v[2], v[3] }')
    w=$(magick identify -format %w $last) h=$(magick identify -format %h $last)
    # the dust is drawn on the whole grid: fade the grid's edges out, so no
    # rectangle shows against the screen around it; the background itself is
    # see-through, for the halo behind the letters
    magick -size "''${w}x''${h}" xc:black -fill white \
      -draw "roundrectangle $((w / 14)),$((h / 9)) $((w - w / 14)),$((h - h / 9)) 40,40" \
      -blur 0x$((h / 14)) mask.png
    for f in raw/*.png; do
      magick $f -fuzz 3% -transparent "$bghex" \( mask.png -alpha copy \) -compose DstIn -composite \
        -define png:compression-level=9 PNG32:$dir/frame-$(basename $f)
    done
    # the hold: a soft halo of the finished letters that breathes
    # (the letters alone, blurred: an amber light with nothing around it)
    magick $last -colorspace gray -level 12%,55% -blur 0x18 -level 0%,45% halo.png
    magick -size "''${w}x''${h}" xc:"#F0B070" halo.png -alpha off -compose CopyOpacity -composite \
      PNG32:$dir/glow.png
    # the password dot
    magick -size 22x22 xc:none -fill '#D99A5B' -draw 'circle 11,11 11,4' PNG32:$dir/bullet.png

    sed -e "s/@BG@/$rgb/g" -e "s/@FRAMES@/${toString frames}/g" ${./elseto.script} >$dir/elseto.script

    cat >$dir/elseto.plymouth <<THEME
    [Plymouth Theme]
    Name=ElSeto
    Description=The ElSeto logo forming out of dust
    ModuleName=script

    [script]
    ImageDir=$dir
    ScriptFile=$dir/elseto.script
    THEME
    echo "$hex" >$dir/background
  ''
