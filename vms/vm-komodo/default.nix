# =============================================================================
# vm-komodo — strix's rootful Docker + Komodo microVM guest
# =============================================================================
#
# Standalone guest (nixosConfigurations.vm-komodo), run on strix by reference via
# ft.microvms.instances.vm-komodo in machines/strix/default.nix. Komodo on
# plaintext defaults; persistent state on the auto host share at /srv/host-share.
# The tap interface (name + MAC) is derived from the VM name by the guest
# baseline, so it always matches the host's ft.microvms lease.
#
# Komodo [secrets] / host auto-apply are not wired yet — pending the decoupled
# guest-secrets design (a standalone guest can't read strix's repoPath-relative
# sops tree the way the old inline ft.dockervm guest did).
# =============================================================================
{ lib, config, ... }:
let
  # Auto-join the tailnet once the guest's sops file exists: komodo.yaml is
  # created in the same runbook step that turns Periphery secrets on, so gate
  # on that toggle (gating on ft.vmSecrets alone would fail activation before
  # the file exists). Until then, join once by hand: ssh root@10.0.100.2 tailscale up
  autoJoinTailnet = config.ft.komodo.secrets.periphery.enable;
in
{
  # The tap interface (name + MAC) is auto-derived from the VM name by the guest
  # baseline, matching the host's ft.microvms lease — nothing to declare here.

  # Sized for the five Komodo stacks (~23 containers: Komodo + Postgres,
  # Jellyfin, AnythingLLM, Home Assistant, the Grafana/Loki/Tempo/Prometheus
  # stack…). The guest-baseline default of 2 vCPU / 2 GiB swaps and wedges
  # dockerd under that load.
  microvm.vcpu = 8;
  microvm.mem = 16384;

  microvm.volumes = [
    {
      image = "/var/lib/microvm/vm-komodo/docker.img";
      mountPoint = "/var/lib/docker";
      # 60 GiB: all stacks' images + named volumes (metrics, logs, AnythingLLM).
      # microvm only creates the image when absent — an existing 20 GiB
      # docker.img must be grown by hand (see containers/komodo-gitops-setup.md).
      size = 61440;
    }
    {
      # tailscaled state: the guest root is wiped on restart, and without this
      # the VM would register as a brand-new tailnet node on every boot.
      image = "/var/lib/microvm/vm-komodo/tailscale.img";
      mountPoint = "/var/lib/tailscale";
      size = 64;
    }
  ];

  # strix's SD card (machines/strix/modules/sdcard.nix) at /srv/sd; RomM and
  # ROMarr mount its roms folder. mkDefault on purpose: the guest baseline's
  # /srv/host-share and ft.vmSecrets' shares are mkDefault too, so this merges
  # with them instead of replacing them.
  microvm.shares = lib.mkDefault [
    {
      source = "/mnt/sd";
      mountPoint = "/srv/sd";
      tag = "sd";
      proto = "virtiofs";
    }
  ];

  # Root login into the guest for docker-vm access (was ft.dockervm.sshAuthorizedKeys).
  # Key-only: disable both password and keyboard-interactive (PAM) auth so root
  # can only log in with the authorized key below.
  services.openssh.enable = true;
  services.openssh.settings = {
    PasswordAuthentication = false;
    KbdInteractiveAuthentication = false;
  };
  users.users.root.openssh.authorizedKeys.keys = [
    "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tAAAAIDgZCe1UZA1E7bCpTWz5NUMHlGUq16nOobSJ2LyyZCP2AAAABHNzaDo= track-prepped-68-Corolla@protonmail.com"
  ];

  # Tailnet node "vm-komodo": Caddy (containers/discoverability.yaml) serves
  # every web UI at http://vm-komodo/<app>/.
  # Tailnet name `home` (the VM's own hostname stays vm-komodo — microvm
  # infra keys off it). Applied with `tailscale set` on every start, so the
  # existing node is renamed in place; Caddy serves Homarr at http://home/.
  services.tailscale.extraSetFlags = [ "--hostname=home" ];

  ft.tailscale = {
    enable = true;
    enableTrayApp = false;
    # autoJoin wires the key through ft.sops, which a microVM guest doesn't
    # use (its sops comes from ft.vmSecrets) — so the key is wired below.
    autoJoin = false;
  };
  sops.secrets."tailscale/authkey" = lib.mkIf autoJoinTailnet { };
  services.tailscale.authKeyFile =
    lib.mkIf autoJoinTailnet
      config.sops.secrets."tailscale/authkey".path;

  # Homarr (containers/discoverability.yaml, bridge homarr0) pings app status
  # through the VM: Caddy on :80 and Home Assistant (host network) on :8123.
  # Only those two ports, only from that bridge.
  networking.firewall.interfaces.homarr0.allowedTCPPorts = [
    80
    8123
  ];

  ft.containers = {
    enable = true;
    runtime = "docker";
    rootless = false;
    compose.enable = true;
  };

  # Guest sops plumbing: mounts the host-shared /var/secrets and decrypts
  # komodo.yaml with the guest's persistent PQ age identity. Declares no secrets by
  # itself — they come from ft.komodo.secrets.* (runbook section B).
  ft.vmSecrets = {
    enable = true;
    # Shared with lyra's Komodo, so it lives under var/secrets/shared/.
    # var/secrets/komodo.yaml is a transitional symlink to it, so a guest
    # still running the old path keeps decrypting until it is rebuilt
    # (`sudo microvm -Ru vm-komodo` on strix); delete the symlink after that.
    sopsFile = "shared/komodo.yaml";
  };

  ft.komodo = {
    enable = true;
    # Decrypt komodo/periphery_secrets from komodo.yaml (runbook section B) and
    # load it into Periphery, so Stacks can use [[KEY]] secrets. Also turns on
    # tailnet auto-join (autoJoinTailnet above).
    secrets.periphery.enable = true;
    # Komodo's own credentials (DB password, JWT + webhook secrets, init admin
    # password) from komodo/env in komodo.yaml instead of the Nix store.
    # Added by `vm-komodo-runbook.sh komodo-env`; the DB password stays what
    # Postgres was initialised with.
    sopsEnv.enable = true;
    backupsPath = "/srv/host-share/backups";
    peripheryRootDirectory = "/srv/host-share/periphery";
    repoCachePath = "/srv/host-share/repo-cache";
    syncPath = "/srv/host-share/syncs";
    includeDiskMounts = [
      "/"
      "/var/lib/docker"
      "/srv/host-share"
    ];
  };
}
