# The SD card (ext4, label "games") as a fixed system mount, shared into
# vm-komodo (vms/vm-komodo, /srv/sd) so RomM and ROMarr use its /roms folder.
#
# Mounted under /mnt/sd rather than at /mnt/sd itself: the VM shares /mnt/sd,
# which always exists, so the VM still boots with the card out. The card
# appears inside the VM whenever it's mounted here (virtiofs follows
# submounts). nofail + a short device timeout keep boot from waiting on it.
{ config, ... }:
let
  user = config.ft.users.mainUser;
in
{
  fileSystems."/mnt/sd/games" = {
    device = "/dev/disk/by-uuid/8ef62147-a672-4c13-829c-73b791709f63";
    fsType = "ext4";
    options = [
      "nofail"
      "noatime"
      "x-systemd.device-timeout=5s"
    ];
  };

  systemd.tmpfiles.rules = [
    "d /mnt/sd 0755 root root -"
    # ROM library root, writable by the main user — the containers run as
    # uid 1000 (ROMarr's PUID, RomM's built-in user).
    "d /mnt/sd/games/roms 0775 ${user} users -"
  ];
}
