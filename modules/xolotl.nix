{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.xolotl;

  cuda = pkgs.cudaPackages_13_1;
  cudaPkgs = [
    cuda.cudatoolkit
    cuda.cuda_nvcc
    cuda.cuda_cudart
    cuda.cccl
    cuda.libcublas
    cuda.libcurand
  ];
  cudaMerged = pkgs.symlinkJoin {
    name = "cuda-13.1-merged";
    paths = cudaPkgs ++ (builtins.concatMap (p: lib.optional (p ? static) p.static) cudaPkgs);
  };

  pythonEnv = pkgs.python3.withPackages (ps:
    with ps; [
      jinja2
      regex
      numpy
      pillow
      aiohttp
      huggingface-hub
      torch
    ]);

  llamaSrc = pkgs.fetchFromGitHub {
    owner = "ggml-org";
    repo = "llama.cpp";
    rev = "6050b467";
    hash = "sha256-MLaDdiMcu3GwitwwuatrUf0onFaXxzOKajfDxWSk5Ec=";
  };

  xolotlPkg = pkgs.gcc13Stdenv.mkDerivation {
    pname = "xolotl-dsv41";
    version = "2f11e877";

    src = pkgs.fetchFromGitHub {
      owner = "Indras-Mirror";
      repo = "Xolotl";
      rev = "2f11e87798ee6c697dcbc712bec9244293508481";
      hash = "sha256-4d6i19+uK1mrz4kZqe2qvxtmsa4t3sT68dV4jVsIVjU=";
    };

    nativeBuildInputs = with pkgs; [
      cmake
      ninja
      pkg-config
      git
      cudaMerged
      autoAddDriverRunpath
    ];

    buildInputs = [
      cudaMerged
      pythonEnv
    ];

    postUnpack = ''
      mkdir -p $sourceRoot/third_party
      cp -r ${llamaSrc} $sourceRoot/third_party/llama.cpp
      chmod -R u+w $sourceRoot/third_party/llama.cpp
      git apply --directory=$sourceRoot/third_party/llama.cpp $sourceRoot/tools/xolotl/ggml/xolotl-ggml.patch
      sed -i 's/CUDA::cublas_static/CUDA::cublas/g' $sourceRoot/third_party/llama.cpp/ggml/src/ggml-cuda/CMakeLists.txt
    '';

    cmakeFlags = [
      "-DCMAKE_BUILD_TYPE=Release"
      "-DSTRATA_ENABLE_CUDA=ON"
      "-DSTRATA_GGML_CUDA=ON"
      "-DSTRATA_MMQ_KQUANTS=ON"
      "-DSTRATA_BUILD_DSV41=ON"
      "-DSTRATA_NATIVE_EXPERTS=ON"
      "-DCMAKE_CUDA_ARCHITECTURES=120a"
      "-DSTRATA_GGML_DIR=../third_party/llama.cpp"
      "-DCUDAToolkit_ROOT=${cudaMerged}"
      "-DCMAKE_CUDA_COMPILER=${cudaMerged}/bin/nvcc"
      "-DCMAKE_CUDA_HOST_COMPILER=${pkgs.gcc13}/bin/g++"
    ];

    ninjaFlags = ["ds41_generate"];

    installPhase = ''
      runHook preInstall
      mkdir -p $out/bin $out/share/xolotl
      cp ds41_generate $out/bin/
      cp -r ../serve ../tools ../strata_control ../data $out/share/xolotl/
      runHook postInstall
    '';
  };

  visionWrapper = pkgs.writeShellScript "ds41-vision" ''
    exec ${pythonEnv}/bin/python3 ${xolotlPkg}/share/xolotl/tools/v41/vision/ds41_vision.py "$@"
  '';

  engineConfig = pkgs.writeText "xolotl-dsv41.json" (builtins.toJSON ({
      exe = "${xolotlPkg}/bin/ds41_generate";
      cwd = "${xolotlPkg}/share/xolotl";
      model_name = cfg.modelName;
      tokenizer = cfg.tokenizerDir;
      ctx = cfg.contextSize;
      args =
        [
          "-m"
          cfg.modelPath
          "--engram"
          cfg.engramDir
          "--rank"
          cfg.rankPath
          "--arena-gib"
          (toString cfg.arenaGib)
          "--kv-q8"
          "--ctx"
          (toString cfg.contextSize)
          "--serve"
        ]
        ++ lib.optional cfg.vision.enable "--vision";
    }
    // lib.optionalAttrs cfg.vision.enable {
      vision = {
        exe = "${visionWrapper}";
        mmproj = cfg.vision.mmprojPath;
        model = cfg.modelPath;
        reference_dir = cfg.vision.referenceDir;
        gpu = false;
        per_image = true;
        standby = true;
        lend_mib = 3600;
        max_tokens = 1024;
      };
    }));
in {
  options.services.xolotl = {
    enable = lib.mkEnableOption "Xolotl DeepSeek-V4.1-Flash inference server";

    port = lib.mkOption {
      type = lib.types.port;
      default = 8080;
    };

    allowedCidr = lib.mkOption {
      type = lib.types.str;
      default = "192.168.0.0/16";
    };

    apiKey = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
    };

    modelName = lib.mkOption {
      type = lib.types.str;
      default = "DeepSeek-V4.1-Flash-1017-XQ";
    };

    modelPath = lib.mkOption {
      type = lib.types.str;
      default = "/nvme0/models/dsv41-xq/v4/V41-XQ-1017-v4.gguf";
    };

    engramDir = lib.mkOption {
      type = lib.types.str;
      default = "/nvme1/engram";
    };

    rankPath = lib.mkOption {
      type = lib.types.str;
      default = "/nvme0/models/dsv41-xq/v4/rank-1017-v4.bin";
    };

    tokenizerDir = lib.mkOption {
      type = lib.types.str;
      default = "/nvme0/models/dsv41-xq/tokenizer";
    };

    arenaGib = lib.mkOption {
      type = lib.types.int;
      default = 72;
    };

    contextSize = lib.mkOption {
      type = lib.types.int;
      default = 32768;
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "christian";
    };

    vision = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Enable multimodal vision encoder (ds41_vision.py) for reading screenshots";
      };

      mmprojPath = lib.mkOption {
        type = lib.types.str;
        default = "/nvme0/models/dsv41-xq/V41-MTP-Vision-1017.gguf";
      };

      referenceDir = lib.mkOption {
        type = lib.types.str;
        default = "/nvme0/models/dsv41-xq/vision-ref/inference";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    networking.firewall.extraCommands = ''
      iptables -A nixos-fw -p tcp --dport ${toString cfg.port} -s ${cfg.allowedCidr} -j nixos-fw-accept
    '';
    networking.firewall.extraStopCommands = ''
      iptables -D nixos-fw -p tcp --dport ${toString cfg.port} -s ${cfg.allowedCidr} -j nixos-fw-accept 2>/dev/null || true
    '';

    systemd.services.xolotl = {
      description = "Xolotl DeepSeek-V4.1-Flash OpenAI/Anthropic API Server";
      after = ["network.target" "local-fs.target"];
      wantedBy = ["multi-user.target"];

      environment = {
        PYTHONPATH = "${xolotlPkg}/share/xolotl";
        STRATA_ARENA_THP = "1";
        # Xolotl answers only to its own host names unless told otherwise.
        # Clients reach it over the LAN under the AD DNS name, so allow that
        # name and the short forms (the firewall still restricts the CIDR).
        STRATA_ALLOWED_HOSTS = "${config.networking.fqdn},${config.networking.hostName},${config.networking.hostName}.local";
        LD_LIBRARY_PATH = "/run/opengl-driver/lib:${cudaMerged}/lib64:${cudaMerged}/lib";
      };

      serviceConfig = {
        Type = "simple";
        User = cfg.user;
        WorkingDirectory = "${xolotlPkg}/share/xolotl";
        LimitMEMLOCK = "infinity";
        Restart = "on-failure";
        RestartSec = "10s";

        ExecStart = let
          authArg =
            if cfg.apiKey != null
            then "--api-key ${cfg.apiKey}"
            else "--no-api-key";
        in ''
          ${pythonEnv}/bin/python3 ${xolotlPkg}/share/xolotl/tools/v41/serve/serve_ds41.py \
            --engine xolotl \
            --config ${engineConfig} \
            --host 0.0.0.0 \
            --port ${toString cfg.port} \
            ${authArg}
        '';
      };
    };
  };
}
