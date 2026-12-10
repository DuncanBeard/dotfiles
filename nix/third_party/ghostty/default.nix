# Ghostty with touchscreen scrolling on Linux (GTK): a local patch,
# ./touchscreen-scroll.patch, on top of nixpkgs' Ghostty.
#
# Stock Ghostty (1.4.0) has no touchscreen handling on GTK. A touch reaches
# its click handler as a left press and release, at the last mouse position
# (touches don't move the pointer), and dragging a finger does nothing. In a
# program with mouse reporting on (pi's fullscreen mode, tmux, vim) a swipe is
# reported as a click wherever the mouse was, e.g. pi expands or collapses a
# tool call instead of scrolling.
#
# The patch adds a touch-only GestureDrag to the terminal surface:
#  - Dragging scrolls, following the finger, through the same path as a
#    touchpad (precision scroll): wheel reports at the touch point when mouse
#    reporting is on, the scrollback otherwise. Vertical only.
#  - A tap (moving less than 8 px) is a left click at the touch point. As with
#    a mouse, a tap on an unfocused split only focuses it.
#  - The existing click handler ignores touch events.
# No long-press selection or kinetic (fling) scrolling.
#
# Upstream: ghostty-org/ghostty#15296 is the same bug on macOS; nothing for
# GTK as of 2026-12-06. Temporary: see the reminder in ../../../AGENTS.md.
{ ghostty }:
let
  # The patch is against this release. Check it still applies (and is still
  # needed) before following a nixpkgs bump.
  base = "1.4.0";
in
if ghostty.version != base then
  throw ''
    nixpkgs now has Ghostty ${ghostty.version}, but the touchscreen scroll
    patch (nix/third_party/ghostty) is for ${base}. If ${ghostty.version}
    scrolls on a touchscreen, back the overlay out (AGENTS.md); otherwise
    rebase touchscreen-scroll.patch onto ${ghostty.version} and update base.''
else
  ghostty.overrideAttrs (old: {
    # Shows in the store path, so the patched build is easy to spot. Only the
    # name: a version suffix would make Ghostty a "tip" build (it reads
    # prerelease versions as its tip channel) and rename the deps cache.
    name = "ghostty-${base}-touch-scroll";
    patches = (old.patches or [ ]) ++ [ ./touchscreen-scroll.patch ];
  })
