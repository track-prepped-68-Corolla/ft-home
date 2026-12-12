{
  lib,
  pkgs,
  config,
  inputs,
  ...
}:
let
  cfg = config.ft.claudeCode;
  system = pkgs.stdenv.hostPlatform.system;
in
{
  options.ft.claudeCode = {
    enable = lib.mkEnableOption "Claude Code CLI" // {
      description = "Installs Claude Code (via numtide/llm-agents.nix). It talks to the Anthropic API directly; sign in once with `claude` (choose your Claude subscription account) and the login is kept in ~/.claude.";
    };
  };

  config = lib.mkIf cfg.enable {
    nix.settings = {
      extra-substituters = lib.mkDefault [ "https://cache.numtide.com" ];
      extra-trusted-public-keys = lib.mkDefault [
        "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
      ];
    };

    environment.systemPackages = [
      inputs.llm-agents.packages.${system}.claude-code
    ];
  };
}
