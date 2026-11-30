{
  lib,
  pkgs,
}: {
  title,
  sectionOrder,
  commands,
}: let
  esc = builtins.fromJSON ''"\u001b"'';
  sgr = code: "${esc}[${code}m";
  len = lib.stringLength;
  rep = n: s: lib.concatStrings (lib.genList (_: s) n);
  max = lib.foldl' lib.max 0;
  pad = n: s: s + rep (n - len s) " ";

  # Unsectioned commands come first, without a heading. Sections missing from
  # sectionOrder follow it, in the order commands name them.
  unsectioned = lib.filter (c: c.section == "") commands;
  sections =
    lib.filter (s: s.commands != [])
    (map (name: {
        inherit name;
        commands = lib.filter (c: c.section == name) commands;
      })
      (lib.remove "" (lib.unique (sectionOrder ++ map (c: c.section) commands))));

  indent = "  ";
  # Unsectioned commands are not indented, so their column is padded by the
  # indent to keep every description aligned.
  cmdWidth =
    max (map (c: len c.command) commands)
    + (
      if sections != []
      then len indent
      else 0
    );

  body = paint: let
    row = prefix: c: prefix + paint "1;97" (pad (cmdWidth - len prefix) c.command) + "  " + paint "90" c.description;
    section = s: [(paint "1;36" s.name)] ++ map (row indent) s.commands;
  in
    lib.concatLists (lib.intersperse [""] (
      lib.optional (unsectioned != []) (map (row "") unsectioned) ++ map section sections
    ));

  # Drawn here rather than by little_boxes, which counts colour codes as
  # visible width. stringLength counts bytes, so non-ASCII text misaligns the
  # right border.
  plain = body (_: s: s);
  width = max ([(len title + 4)] ++ map len plain);
  inner = width + 2;

  render = colour: let
    paint = code: s:
      if colour
      then sgr code + s + sgr "0"
      else s;
    border = paint "90";
    top = border "╭─┤" + " ${paint "1;35" title} " + border ("├" + rep (inner - len title - 5) "─" + "╮");
    line = text: painted: border "│" + " " + painted + rep (width - len text) " " + " " + border "│";
    bottom = border ("╰" + rep inner "─" + "╯");
  in
    pkgs.writeText "banner.txt" (lib.concatLines (["" top] ++ lib.zipListsWith line plain (body paint) ++ [bottom ""]));
in
  # Printed to stderr and only for a terminal, so `nix develop -c` output stays clean in scripts.
  ''
    if [ -t 2 ]; then
      if [ -n "''${NO_COLOR:-}" ]; then
        cat ${render false} >&2
      else
        cat ${render true} >&2
      fi
    fi
  ''
