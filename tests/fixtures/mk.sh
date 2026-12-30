#!/bin/sh
# tests/fixtures/mk.sh -- the DVI files Knuth's TeX writes for the fixtures
#
# Usage: sh tests/fixtures/mk.sh [NAME...]
#
# Runs `tex -ini` on each NAME.tex here (every one when none is named) and
# keeps NAME.dvi beside it: what the suite holds x-tex's output to.  The
# inputs set \year, \month, \day and \time, which are all of the clock a
# DVI file carries, so a file made on another day is the same file.  It
# needs a TeX installation and is run by hand; the suite needs none.
set -e

here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

[ $# -gt 0 ] || set -- $(cd "$here" && ls *.tex | sed 's/\.tex$//')
for name; do
	cp "$here/$name.tex" "$work/"
	[ -d "$here/$name" ] && cp -R "$here/$name" "$work/"
	(cd "$work" && tex -ini -interaction=batchmode "$name.tex" >/dev/null) || {
		cat "$work/$name.log" >&2
		exit 1
	}
	cp "$work/$name.dvi" "$here/$name.dvi"
	echo "$name.dvi"
done
