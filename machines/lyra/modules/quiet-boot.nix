# Quiet boot for the TV: no Limine menu and no scrolling boot log.
#
# Limine's quiet mode hides the menu, and the 1s timeout is the escape hatch:
# press any key during it to bring the menu back (older generations, UEFI).
# Plymouth covers the kernel/systemd output with a splash until SDDM's
# autologin takes over; the log levels keep the text console silent too.
_: {
  boot.loader.timeout = 1;
  boot.loader.limine.extraConfig = "quiet: yes";

  boot.plymouth.enable = true;
  boot.consoleLogLevel = 3;
  boot.initrd.verbose = false;
  boot.kernelParams = [
    "quiet"
    "splash"
    "udev.log_level=3"
    "rd.udev.log_level=3"
    "systemd.show_status=auto"
    "rd.systemd.show_status=auto"
  ];
}
