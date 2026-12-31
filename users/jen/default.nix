# =============================================================================
# jen — Home Manager Configuration
# =============================================================================
#
# Discovered by the generator at users/jen/default.nix and becomes
# homeConfigurations.jen@x86_64-linux. Used on brigid (ThinkPad T14).
#
# First activation, logged in as jen:  ft home-switch
# =============================================================================
{ config, pkgs, ... }:

{
  imports = [
    ../../modules/home
  ];

  # --- IDENTITY ---
  home.username = "jen";
  ft.core.stateVersion = "25.05";
  ft.repoPath = "/src/ft-home"; # matches machines/brigid

  # --- ENVIRONMENT ---
  home.sessionVariables.NH_FLAKE = config.ft.repoPath;

  # --- PACKAGES ---
  # Plasma ships no web browser.
  home.packages = [ pkgs.brave ];
}
