#!/usr/bin/env perl
# Replaces the colour emoji in HyDE's menus, prompts and notifications with
# monochrome Nerd Font glyphs, so every icon on screen comes from the same
# icon font and follows the theme colours. Emoji without a sensible glyph are
# dropped. The emoji and glyph pickers keep their data: they exist to insert
# emoji.
#
# Usage: no-emoji.pl DIR   (rewrites text files under DIR in place)
use strict;
use warnings;
use utf8;
use File::Find;

my %glyph = (
  "\x{1F512}" => "\x{F023}",    # lock
  "\x{1F513}" => "\x{F09C}",    # unlock
  "\x{1F50E}" => "\x{F002}",    # search
  "\x{1F310}" => "\x{F0AC}",    # globe
  "\x{1F4CC}" => "\x{F08D}",    # pin
  "\x{2699}"  => "\x{F013}",    # gear
  "\x{2328}"  => "\x{F11C}",    # keyboard
  "\x{1F4DC}" => "\x{F1DA}",    # history
  "\x{1F3DE}" => "\x{F03E}",    # image
  "\x{1F5D1}" => "\x{F1F8}",    # trash
  "\x{2795}"  => "\x{F067}",    # plus
  "\x{2796}"  => "\x{F068}",    # minus
  "\x{1F508}" => "\x{F026}",    # speaker
  "\x{1F514}" => "\x{F0F3}",    # bell
  "\x{1F4E3}" => "\x{F0A1}",    # bullhorn
  "\x{1F4DD}" => "\x{F044}",    # edit
  "\x{1F4D3}" => "\x{F02D}",    # book
  "\x{1F4CA}" => "\x{F080}",    # chart
  "\x{1F4BE}" => "\x{F0C7}",    # save
  "\x{1F4E6}" => "\x{F187}",    # package
  "\x{1F680}" => "\x{F135}",    # rocket
  "\x{1F3A8}" => "\x{F1FC}",    # paint brush
  "\x{1FA9F}" => "\x{F2D0}",    # window
  "\x{2B07}"  => "\x{F063}",    # arrow down
  "\x{2B06}"  => "\x{F062}",    # arrow up
  "\x{274C}"  => "\x{F00D}",    # cross
  "\x{2705}"  => "\x{F00C}",    # check
  "\x{2713}"  => "\x{F00C}",    # check
  "\x{26A0}"  => "\x{F071}",    # warning
  "\x{23F3}"  => "\x{F254}",    # hourglass
  "\x{231B}"  => "\x{F254}",    # hourglass
  "\x{23F8}"  => "\x{F04C}",    # pause
  "\x{23FE}"  => "\x{F186}",    # sleep -> moon
  "\x{2622}"  => "\x{F071}",    # radioactive -> warning
  # weather (Nerd Font weather icons)
  "\x{2600}"  => "\x{E30D}",    # sunny
  "\x{26C5}"  => "\x{E302}",    # partly cloudy
  "\x{2601}"  => "\x{E312}",    # cloudy
  "\x{1F327}" => "\x{E318}",    # rain
  "\x{26C8}"  => "\x{E31D}",    # thunderstorm
  "\x{1F328}" => "\x{E31A}",    # snow
  "\x{2744}"  => "\x{F2DC}",    # snowflake
  "\x{1F30A}" => "\x{E37A}",    # waves
  "\x{1F305}" => "\x{E34C}",    # sunrise
  "\x{1F307}" => "\x{E34D}",    # sunset
  # temperatures
  "\x{1F30B}" => "\x{F2C7}",    # thermometer full
  "\x{1F525}" => "\x{F2C8}",    # thermometer three quarters
);
my $known = join "|", map { quotemeta } sort { length $b <=> length $a } keys %glyph;

# Everything else in the emoji blocks is removed.
my $emoji = qr/[\x{1F000}-\x{1FAFF}\x{2728}\x{1F44B}]/;

my $root = shift or die "usage: $0 DIR\n";
my @skip = qw(emoji.db glyph.db emoji-picker.sh glyph-picker.sh);

find(
  {
    no_chdir => 1,
    wanted   => sub {
      my $f = $File::Find::name;
      return if -l $f || !-f $f || -B $f;
      my $name = (split m{/}, $f)[-1];
      return if grep { $_ eq $name } @skip;
      open my $in, "<:encoding(UTF-8)", $f or return;
      local $/;
      my $text = <$in>;
      close $in;
      return unless defined $text;
      my $orig = $text;
      $text =~ s/($known)\x{FE0F}?/$glyph{$1}/g;
      $text =~ s/$emoji\x{FE0F}?//g;
      $text =~ s/\x{FE0F}//g;    # a presentation selector left on its own
      return if $text eq $orig;
      my $mode = (stat $f)[2] & 07777;
      open my $out, ">:encoding(UTF-8)", $f or die "$f: $!\n";
      print $out $text;
      close $out;
      chmod $mode, $f;
    },
  },
  $root
);
