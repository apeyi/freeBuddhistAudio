# Tile icons

White symbols on the generated tiles (Home collections, Explore themes and Start here), shared by
Android and iOS. Each SVG is 640 x 640, one colour, even-odd fills. `icons.json` lists them with
their family (icons of one family never touch), white opacity, size factor and centre.

The 12 icons here were drawn for Free Buddhist Audio.

Dharmachakra also has icons whose licence does not allow a public repo. They go in
`fbaudio-shared/tile-icons-private/` (gitignored: never commit it, or anything made from it), as
SVGs with their own `icons.json` in the same form. Both apps pick that folder up when it is there
at build time and use only the icons in this folder when it isn't.
