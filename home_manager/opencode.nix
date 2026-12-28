{ config, lib, pkgs, ... }:

let
  cfg = config.programs.opencode.xolotl;
in
{
  options.programs.opencode.xolotl = {
    enable = lib.mkEnableOption "connect OpenCode to your Xolotl DeepSeek-V4.1-Flash server";

    baseURL = lib.mkOption {
      type = lib.types.str;
      default = "http://192.168.10.249:8080/v1";
      example = "http://127.0.0.1:8080/v1";
      description = "OpenAI-compatible base URL of your Xolotl server (including /v1)";
    };

    modelId = lib.mkOption {
      type = lib.types.str;
      default = "DeepSeek-V4.1-Flash-1017-XQ";
      description = "Model ID exposed by your Xolotl server";
    };

    contextLimit = lib.mkOption {
      type = lib.types.int;
      default = 524288;
      description = "Context window configured on the Xolotl server (--ctx)";
    };

    outputLimit = lib.mkOption {
      type = lib.types.int;
      default = 8192;
      description = "Maximum output tokens per turn";
    };

    setDefault = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Set Xolotl DeepSeek-V4.1-Flash as OpenCode's default model";
    };

    apiKeyEnv = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "XOLOTL_API_KEY";
      description = "Optional environment variable name holding the bearer API key (leave null if using --no-api-key)";
    };

    enableNixGitMcp = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Enable mcp-nixos and mcp-server-git for NixOS and Git assistance";
    };
  };

  config = lib.mkIf cfg.enable {
    programs.opencode = {
      enable = true;

      settings = {
        model = lib.mkIf cfg.setDefault "xolotl/${cfg.modelId}";

        providers.xolotl = {
          name = "Xolotl (Local)";
          package = "@opencode/ai/providers/openai-compatible";
          settings = {
            baseURL = cfg.baseURL;
          } // lib.optionalAttrs (cfg.apiKeyEnv != null) {
            apiKey = "{env:${cfg.apiKeyEnv}}";
          };
          models.${cfg.modelId} = {
            name = "DeepSeek-V4.1-Flash (Xolotl)";
            modelID = cfg.modelId;
            # Xolotl serves DeepSeek-V4.1-Flash with --vision, emits tool calls and
            # streams its thinking in `reasoning_content`. Reasoning effort is
            # understood as low/medium/xhigh and can be turned off entirely.
            capabilities = {
              tools = true;
              input = [ "text" "image" ];
              output = [ "text" ];
              reasoning = {
                supported = true;
                toggle = true;
                effort = [ "low" "medium" "xhigh" ];
              };
            };
            compatibility = {
              reasoningField = "reasoning_content";
            };
            limit = {
              context = cfg.contextLimit;
              output = cfg.outputLimit;
            };
          };
        };

        mcp = lib.mkIf cfg.enableNixGitMcp {
          nixos = {
            type = "local";
            command = [ "${pkgs.lib.getExe' pkgs.mcp-nixos "mcp-nixos"}" ];
          };
          git = {
            type = "local";
            command = [ "${pkgs.lib.getExe' pkgs.mcp-server-git "mcp-server-git"}" ];
          };
        };
      };
    };
  };
}

