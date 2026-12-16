{
  config,
  lib,
  overlays,
  pkgs,
  ...
}: let
  cfg = config.casoftware;
in {
  imports = [
  ];

  options.casoftware = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether to install the standard software on this computer
      '';
    };
    # domains = lib.mkOption {
    #   type = lib.types.listOf lib.types.str;
    #   default = [];
    #   description = ''
    #     Domains for which to request certificates
    #   '';
    # };
  };

  config = lib.mkIf cfg.enable {
    nixpkgs = {
      inherit overlays;
      config = {
        allowUnfreePredicate = pkg:
          builtins.elem (lib.getName pkg) [
            "canon-cups-ufr2"
            "cuda_cccl"
            "cuda_crt"
            "cuda_cudart"
            "cuda_nvcc"
            "cuda_nvrtc"
            "cuda-merged"
            "cuda_cuobjdump"
            "cuda_gdb"
            "cuda_nvdisasm"
            "cuda_nvprune"
            "cuda_cupti"
            "cuda_cuxxfilt"
            "cuda_nvml_dev"
            "cuda_profiler_api"
            "cuda_sanitizer_api"
            "cudnn"
            "libcufile"
            "libcurand"
            "libcusolver"
            "libcusparse"
            "libcusparse_lt"
            "libnvjitlink"
            "libnvfatbin"
            "libnvshmem"
            "torch"
            "triton"
            "cccl"
            "filebot"
            "google-chrome"
            "libcublas"
            "libcufft"
            "libnpp"
            "libnvvm"
            "makemkv"
            "nvidia-settings"
            "nvidia-x11"
            "unrar"
            "linux-UFRII-drv-v640-m17n"
          ];
      };
    };

    programs = {
      bat.enable = true;
      cdemu.enable = true;
      command-not-found.enable = false;
      direnv = {
        enableBashIntegration = true;
        nix-direnv.enable = true;
      };
      flashprog.enable = true;
      fuse.enable = true;
      git.enable = true;
      iotop.enable = true;
      java = {
        binfmt = true;
        enable = true;
      };
      less.enable = true;
      minipro.enable = true;
      nix-index = {
        enableBashIntegration = true;
      };
      screen.enable = true;
      tcpdump.enable = true;
      vivid = {
        enable = true;
        theme = "solarized-dark";
      };
      yazi = {
        enable = true;
      };
    };

    boot.kernel.sysctl."kernel.yama.ptrace_scope" = lib.mkDefault 0;

    environment.systemPackages = with pkgs; [
      psmisc
      reptyr
      rsync
    ];
  };
}
