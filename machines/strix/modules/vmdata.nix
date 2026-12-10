# vm-komodo's app data, browsable on strix at /opt/vmdata/komodo.
#
# The VM keeps everything under /srv/host-share/containers, which is strix's
# /var/lib/microvm/vm-komodo/share/containers (a virtiofs share). Bind-mount
# that folder at /opt/vmdata/komodo so it's easy to find, and give the main
# user read/write on it via POSIX ACLs (the share itself is root-only).
#
# Not /opt/containers: that is the framework's default ft.containers.dataDir,
# which would collide if host-side containers are ever enabled on strix.
{ config, ... }:
let
  src = "/var/lib/microvm/vm-komodo/share/containers";
  user = config.ft.users.mainUser;
in
{
  fileSystems."/opt/vmdata/komodo" = {
    device = src;
    fsType = "none";
    options = [
      "bind"
      "nofail"
    ];
  };

  systemd.tmpfiles.rules = [
    "d ${src} 0770 root root -"
    # Recursive (A+): existing files now, and default ACLs (d:) so new files
    # the VM creates inherit access. Re-applied on every boot and switch.
    "A+ ${src} - - - - u:${user}:rwX,d:u:${user}:rwX"
  ];
}
