# Nightly backup of lyra's media-stack config (ft.backup / restic).
#
# The stack keeps its app config and databases on the NVMe under
# ft.containers.dataDir/media (see media-stack.nix); bulk data (downloads,
# tv/movies, roms) lives on the USB drive and isn't backed up. Same shape and
# same password as strix's backup (machines/strix/modules/backup.nix), so the
# two can later share one off-box repository.
#
# Restore: sudo restic-ft snapshots
#          sudo restic-ft restore latest --target /tmp/restore --include <path>
{ config, ... }:
let
  configRoot = "${config.ft.containers.dataDir}/media";
in
{
  sops.secrets."restic/password".sopsFile = "${config.ft.repoPath}/var/secrets/backup.yaml";

  ft.backup = {
    enable = true;
    repository = "/opt/backups/restic";
    passwordFile = config.sops.secrets."restic/password".path;
    paths = [ configRoot ];
    exclude = [
      # Regenerable caches: artwork, thumbnails, transcodes, Redis.
      "${configRoot}/jellyfin/cache"
      "${configRoot}/romm/redis"
      "MediaCover"
    ];
  };

  systemd.tmpfiles.rules = [ "d /opt/backups 0700 root root -" ];
}
