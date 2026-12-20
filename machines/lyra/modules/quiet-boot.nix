# Quiet boot for the TV: no Limine menu and no scrolling boot log.
#
# Limine's quiet mode hides the menu, and the 1s timeout is the escape hatch:
# press any key during it to bring the menu back (older generations, UEFI).
# Plymouth covers the kernel/systemd output with a splash until SDDM's
# autologin takes over; the log levels keep the text console silent too.
#
# The splash uses adi1090x's "lone" theme. Without a theme set, NixOS uses
# "bgrt", which redraws the firmware's GMKtec logo for the whole boot.
{ pkgs, ... }:
{
  boot.loader.timeout = 1;
  boot.loader.limine.extraConfig = "quiet: yes";

  boot.plymouth = {
    enable = true;
    theme = "lone";
    themePackages = [
      (pkgs.adi1090x-plymouth-themes.override { selected_themes = [ "lone" ]; })
    ];
  };
  boot.consoleLogLevel = 3;
  boot.kernelParams = [
    "quiet"
    "splash"
    "udev.log_level=3"
    "rd.udev.log_level=3"
    "systemd.show_status=auto"
    "rd.systemd.show_status=auto"
  ];
}
