{lib, ...}: let
  # keyboardDarwin.nix is redundant with keyboard.nix, which handles Darwin too
  moduleFiles = builtins.filter (
    file:
      builtins.baseNameOf file
      != "default.nix"
      && builtins.baseNameOf file != "keyboardDarwin.nix"
  ) (lib.filesystem.listFilesRecursive ./.);
in {
  imports = moduleFiles;
}
