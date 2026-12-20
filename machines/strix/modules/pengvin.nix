{
  lib,
  pkgs,
  config,
  inputs,
  ...
}:
let
  cfg = config.ft.pengvin;
  inherit (pkgs.stdenv.hostPlatform) system;
  src = inputs.pengvin;

  # Menu entries and icons. The launcher's own "add shortcut" writes entries
  # into ~/.local pointing at a store path that goes stale on the next
  # rebuild; these point at `pengvin` on PATH instead. The title entry stays
  # hidden: it only lets desktops resolve the running game's window.
  desktop = pkgs.runCommand "pengvin-desktop" { } ''
    icons=$out/share/icons/hicolor
    install -Dm644 ${src}/crates/pengvin-gui/assets/icon-256.png $icons/256x256/apps/pengvin.png
    install -Dm644 ${src}/crates/pengvin-gui/assets/icon-512.png $icons/512x512/apps/pengvin.png
    install -Dm644 ${src}/crates/pengvin-gui/assets/title-256.png $icons/256x256/apps/pengvin-title.png
    install -Dm644 ${src}/crates/pengvin-gui/assets/title-512.png $icons/512x512/apps/pengvin-title.png
    mkdir -p $out/share/applications
    cat > $out/share/applications/pengvin.desktop <<'DESKTOP'
    [Desktop Entry]
    Type=Application
    Name=PengVIn Launcher
    Comment=Set up and run the title
    Exec=pengvin gui
    Icon=pengvin
    Categories=Game;
    StartupWMClass=pengvin
    Terminal=false
    DESKTOP
    cat > $out/share/applications/pengvin-title.desktop <<'DESKTOP'
    [Desktop Entry]
    Type=Application
    Name=PengVIn Title
    Exec=pengvin run
    Icon=pengvin-title
    NoDisplay=true
    StartupWMClass=pengvin-title
    Terminal=false
    DESKTOP
    sed -i 's/^    //' $out/share/applications/*.desktop
  '';

  # Upstream's hidraw rules: DualSense adaptive triggers / light bar and
  # 8BitDo Ultimate 2 rumble need user write access to the hidraw node.
  udevRules = pkgs.runCommand "pengvin-udev-rules" { } ''
    install -Dm644 -t $out/lib/udev/rules.d ${src}/udev/*.rules
  '';
in
{
  options.ft.pengvin = {
    enable = lib.mkEnableOption "PengVIn" // {
      description = "Installs PengVIn (built from its Radicle repo via the pengvin flake input) with menu entries and its controller udev rules. Run `pengvin gui` (or the PengVIn Launcher entry), point it at a dump of the Xbox Series title (`game = ...` in its config; the Steam PC release is not what it runs), and let `pengvin setup` build the patched RADV into your home directory. Updates come from `nix flake update pengvin`, not the launcher's Radicle updater.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [
      inputs.pengvin.packages.${system}.pengvin
      desktop
    ];

    services.udev.packages = [ udevRules ];
  };
}
