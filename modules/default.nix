{lib, ...}: let
  # keyboardDarwin.nix is only used by the Darwin host, which imports it
  # explicitly; skip it here to avoid a duplicate definition
  moduleFiles = builtins.filter (
    file:
      builtins.baseNameOf file
      != "default.nix"
      && builtins.baseNameOf file != "keyboardDarwin.nix"
  ) (lib.filesystem.listFilesRecursive ./.);
in {
  imports = moduleFiles;
}
