# =============================================================================
# lyra — media stack host (USB media drive + rootless podman + Komodo)
# =============================================================================
#
# A lean copy of strix's Komodo `media` stack (containers/lyra/media.yaml),
# run natively on lyra under rootless podman — no microVM, so no fixed RAM
# block is reserved and Jellyfin can use the 680M for VAAPI. lyra is a
# TV/gaming box first: every container runs in the podman service account's
# user slice, which gets a low CPU/IO weight and a soft memory ceiling so
# Gaming Mode always wins under contention.
#
# Storage split: app config/databases on the NVMe (ft.containers.dataDir),
# bulk data (downloads, tv/movies/youtube, roms) on the USB HDD at /mnt/media.
#
# Web UIs are reachable on the tailnet only: ft.tailscale trusts tailscale0,
# and rootless podman's published ports are ordinary host sockets, so the NixOS
# firewall keeps them off the LAN.
#
# BRING-UP (in order):
#   1. Format the USB drive (destroys its contents; check the device with
#      `lsblk -f` first):
#        sudo mkfs.ext4 -L lyra-media /dev/sdX
#      then, once this config is deployed and the drive is mounted:
#        sudo install -d -o podman -g podman \
#          /mnt/media/data/{downloads,media/tv,media/movies,media/youtube,media/youtube/MeTube,roms}
#   2. Let lyra read strix's Komodo secrets (var/secrets/komodo.yaml — the
#      same Komodo credentials and Periphery [secrets] vm-komodo uses):
#      a. On lyra: `sudo cat /var/lib/sops-nix/key.pub` prints its
#         post-quantum age1pq1… recipient (ft.sops.usePQ). Add it to
#         var/secrets/.sops.yaml as `&lyra_pq` and to the komodo\.yaml
#         creation_rule (not the classical &lyra — see the hard rules).
#      b. On strix (it can decrypt komodo.yaml):
#           sops updatekeys var/secrets/komodo.yaml
#      lyra's stack reuses strix's [secrets] as-is, WIREGUARD_PRIVATE_KEY
#      included (one ProtonVPN key, two hosts; restart gluetun on one if both
#      ever land on the same server).
#   3. Flip komodoReady below to true and deploy. Komodo comes up on
#      http://lyra:9120 with real credentials — never the store defaults.
#   4. Auto-reconcile Komodo with containers/lyra/ on every switch: in
#      Komodo (http://lyra:9120) → Settings → API Keys, create a key, add it
#      to var/secrets/komodo.yaml (lyra's own key — strix's api_env is for
#      vm-komodo's instance and doesn't exist on lyra's):
#        komodo:
#            lyra_api_env: |
#                KOMODO_API_KEY=K-...
#                KOMODO_API_SECRET=S-...
#      then flip autoApplyReady below to true and deploy. The sync manifest
#      (containers/lyra/komodo-sync.toml) is regenerated with
#        ft komodo-sync lyra
#      after adding or removing a compose file in containers/lyra/.
# =============================================================================
{ config, lib, ... }:
let
  cCfg = config.ft.containers;
  uid = toString cCfg.uid;

  mediaMount = "/mnt/media";
  configRoot = "${cCfg.dataDir}/media";
  # strix's vm-komodo secrets, shared with lyra (bring-up step 2). Read from
  # the flake's own (encrypted) copy, so each deploy carries the matching file;
  # a ft.repoPath string would read whatever the on-disk checkout holds, which
  # comin never updates.
  komodoSecrets = ../../../var/secrets/komodo.yaml;

  # Gate for everything that needs lyra on komodo.yaml (bring-up step 2).
  # Komodo stays off until then, rather than starting on the tailnet with the
  # store-baked admin/admin defaults.
  komodoReady = true;

  # Gate for the GitOps auto-apply (bring-up step 4): needs komodoReady plus
  # komodo/lyra_api_env in komodo.yaml, which only exists once Komodo runs.
  autoApplyReady = true;
in
{
  # --- USB media drive ---
  # By label, so the exact USB device path doesn't matter. nofail + a short
  # device timeout: lyra boots normally (and Gaming Mode comes up) with the
  # drive unplugged.
  fileSystems.${mediaMount} = {
    device = "/dev/disk/by-label/lyra-media";
    fsType = "ext4";
    options = [
      "nofail"
      "noatime"
      "x-systemd.device-timeout=10s"
    ];
  };

  # --- Container runtime: rootless podman ---
  ft.containers = {
    enable = true;
    runtime = "podman";
    rootless = true;
    compose.enable = true;
  };

  # Host-side render/video access for the service account. Jellyfin itself
  # doesn't rely on these (they don't carry into a rootless container over
  # the Docker API); it reaches /dev/dri/renderD128 through its 0666 mode.
  users.users.${cCfg.user}.extraGroups = [
    "render"
    "video"
  ];

  # Every rootless container lives under user-<uid>.slice. Weight 20 against
  # the default 100 of the media user's session slice (Steam/gamescope): under
  # contention the containers get ~1/6 of the CPU/IO, uncontended they get it
  # all. MemoryHigh is a soft ceiling — the stack is throttled and reclaimed
  # above it instead of pushing the TV session into swap.
  systemd.slices."user-${uid}" = {
    overrideStrategy = "asDropin";
    sliceConfig = {
      CPUWeight = 20;
      IOWeight = 20;
      MemoryHigh = "6G";
    };
  };

  # No drive, no containers: the podman account's user manager (and with it
  # the podman socket) only starts once /mnt/media is mounted, so a missing
  # drive can never make the stack write downloads into the empty mountpoint
  # on the NVMe.
  # A raw unit drop-in rather than systemd.services: the latter would also
  # inject NixOS's default service PATH/locale environment into the user
  # manager.
  systemd.units."user@${uid}.service" = {
    overrideStrategy = "asDropin";
    text = ''
      [Unit]
      RequiresMountsFor=${mediaMount}
    '';
  };

  # Per-app config dirs on the NVMe, owned by the service account (container
  # root under rootless podman). Created up front so a bind mount never fails
  # on a missing source or gets materialised with the wrong owner.
  # List every intermediate dir too (jellyfin, romm): one tmpfiles creates
  # implicitly is root-owned, and tmpfiles then refuses the podman → root
  # "unsafe path transition" and skips everything beneath it.
  systemd.tmpfiles.rules = map (dir: "d ${configRoot}/${dir} 0750 ${cCfg.user} ${cCfg.user} -") [
    ""
    "qbittorrent"
    "sabnzbd"
    "jellyfin"
    "jellyfin/config"
    "jellyfin/cache"
    "sonarr"
    "radarr"
    "prowlarr"
    "seerr"
    "pinchflat"
    "metube"
    "romm"
    "romm/db"
    "romm/resources"
    "romm/assets"
    "romm/config"
    "romm/redis"
    "romarr"
  ];

  # --- Komodo (Core + Periphery + FerretDB) ---
  ft.komodo = lib.mkIf komodoReady {
    enable = true;
    timezone = config.time.timeZone;
    includeDiskMounts = [
      "/"
      mediaMount
    ];
    sopsEnv.enable = true;
    secrets.periphery.enable = true;
    # Reconcile only lyra's own stacks (containers/lyra/), never strix's
    # containers/ — each Komodo instance applies its own sync manifest.
    autoApply = {
      enable = autoApplyReady;
      containersDir = "containers/lyra";
      apiEnvSecret = "komodo/lyra_api_env";
    };
  };

  # Shared with strix's vm-komodo: same Komodo credentials and Periphery
  # [secrets], read from komodo.yaml rather than lyra's default secrets.yaml.
  sops.secrets = lib.mkIf komodoReady {
    "komodo/env".sopsFile = komodoSecrets;
    "komodo/periphery_secrets".sopsFile = komodoSecrets;
    "komodo/lyra_api_env" = lib.mkIf autoApplyReady { sopsFile = komodoSecrets; };
  };
}
