# Nightly backup of vm-komodo's container config (ft.backup / restic).
#
# Everything the containers keep (*arr, Jellyfin, SABnzbd, qBittorrent, RomM,
# Homarr, Caddy, Home Assistant, ...) lives under the VM's host share, so
# backing up that one folder on strix covers them all. Media and downloads
# are skipped: they're bulk data, not configuration.
#
# For now the repository is a local folder on strix. That protects against
# mistakes and corruption but not against losing the machine. Point
# `repository` somewhere off-box later (sftp:, s3:, rclone:) without touching
# anything else.
#
# Restore: sudo restic-ft snapshots
#          sudo restic-ft restore latest --target /tmp/restore --include <path>
#
# The password comes from restic/password in var/secrets/secrets.yaml. Keep a
# copy of it outside strix: without it every snapshot is unreadable.
{ config, ... }:
let
  share = "/var/lib/microvm/vm-komodo/share/containers";
in
{
  sops.secrets."restic/password" = { };

  ft.backup = {
    enable = true;
    repository = "/opt/backups/restic";
    passwordFile = config.sops.secrets."restic/password".path;
    paths = [ share ];
    exclude = [
      "${share}/media/tv"
      "${share}/media/movies"
      "${share}/media/downloads"
      # Regenerable caches: artwork, thumbnails, transcodes.
      "${share}/media/config/jellyfin/cache"
      "${share}/media/config/jellyfin/data/transcodes"
      "MediaCover"
    ];
  };

  systemd.tmpfiles.rules = [ "d /opt/backups 0700 root root -" ];
}
