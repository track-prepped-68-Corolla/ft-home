# =============================================================================
# lyra — Media PC Host Configuration
# =============================================================================
#
# Discovered by lib/generator.nix at machines/lyra/default.nix
# and becomes nixosConfigurations.lyra.
#
# PROVISIONING CHECKLIST
#   1. Boot target into NixOS live environment
#   2. Run `lsblk` and update ft.diskBtrfs.device if not /dev/nvme0n1
#   3. Run `ft generate-facts lyra <ip>` to commit machines/lyra/var/facter.json
#      (ft.facter is already wired below — it no-ops until that file exists)
#   4. Populate ft.ssh.authorizedKeys with your public key(s)
#   5. `ft secrets-init lyra` stages a post-quantum age identity for the
#      install; put its age1pq1 recipient into &lyra in var/secrets/.sops.yaml
#      and run `sops updatekeys` on every secrets file
#   6. Run nixos-anywhere pointing at ft-home#lyra
#      tailscale auto-joins on first boot via ft.tailscale.autoJoin — no
#      manual `tailscale up` needed once var/secrets/secrets.yaml carries a
#      valid tailscale/authkey
# =============================================================================
{ config, pkgs, ... }:

let
  # var/local/repoPath is a single file shared by every machine's default.nix,
  # but the fleet isn't homogeneous: it currently holds joe's strix checkout
  # path (/home/joe/git/ft-home), which strix's own ft.cli setup depends on.
  # lyra has no joe user and follows the @src convention (see ft.diskBtrfs /
  # disko-btrfs.nix), so it needs its own value rather than reading that file.
  repoPath = "/src/ft-home";
in
{
  imports = [
    ./modules
    ../../modules/nixos
  ];

  # --- IDENTITY ---
  networking.hostName = "lyra";
  # Fixed time zone. Left unset, Steam's Gaming Mode reads "Etc/Unknown" and
  # fails to render ("Invalid time zone specified"). Setting it makes
  # /etc/localtime read-only, so Steam's own time zone picker won't apply.
  time.timeZone = "America/New_York";
  ft.repoPath = repoPath;
  # System-wide (not per-user Home Manager) so `nh os switch`/`nh home switch`
  # work for any login shell, including admin's, without requiring a Home
  # Manager profile to have been activated first.
  environment.sessionVariables = {
    NH_FLAKE = repoPath;
    # nixpkgs' Steam sandbox rebuilds /etc/localtime from the host's and on
    # lyra ends up pointing at the bare /usr/share/zoneinfo directory, so
    # Steam's UI resolves "Etc/Unknown" ("Invalid time zone specified").
    # Chromium/ICU checks TZ before /etc/localtime, so name the zone directly.
    TZ = config.time.timeZone;
  };

  # --- USERS ---
  # admin is always created by ft.admin as the wheel/SSH management account
  # (ft.users filters it out of its own user lists). media is an unprivileged
  # autologin user for the TV-facing session.
  ft.users = {
    mainUser = "admin";
    normalUsers = [ "media" ];
  };
  users.users.admin.initialPassword = "nixos";
  # media is a kiosk autologin user — no password (login is autologin-only) and
  # no screen lock (see users/media: kscreenlocker disabled), so the TV session
  # never demands credentials. admin remains the recoverable account.
  # media is deliberately NOT in the `input` group: that grants raw read access
  # to every /dev/input device (a keylogging primitive for anything running as
  # media, e.g. game mods). Games don't need it — gamescope/Plasma open input
  # devices via logind, Steam Input reaches controllers through the
  # steam-hardware uaccess udev rules, and ft.frameShell grants `uinput`
  # separately.
  users.mutableUsers = true;

  # --- DISPLAY MANAGER ---
  # SDDM + media autologin are owned by ft.jovian.autoStart (see GAMESCOPE
  # SESSION below), which boots straight into Gaming Mode.

  # --- FEATURE TOGGLES ---
  ft.limine.enable = true;
  ft.plasma.enable = true;
  # Still installed as a selectable SDDM session; not
  # the default session — ft.jovian.autoStart makes that gamescope-wayland.
  ft.plasmaBigscreen.enable = true;
  ft.gaming.enable = true;
  # ft.jovian provides its own gamescope wrapper for the Big Picture
  # session; ft.gaming's standalone wrapper conflicts with it on
  # security.wrappers.gamescope.source.
  ft.gaming.gamescope.enable = false;
  # Let the Steam Controller receiver (an OpenPuck dongle presenting Valve's
  # puck ID 28de:1304) wake lyra from suspend: a Steam button press powers the
  # controller back on and the dongle sends a USB remote-wakeup. Also needs USB
  # wake from S3 allowed in the BIOS.
  ft.gaming.controllerWake.enable = true;
  # Lossless Scaling frame generation (lsfg-vk Vulkan layer + lsfg-vk-ui).
  # Needs Lossless Scaling owned and installed in media's Steam library (force
  # a Proton tool on it so Steam downloads it); configure profiles with
  # lsfg-vk-ui from Desktop Mode.
  ft.gaming.losslessScaling.enable = true;
  # Steam Frame standalone shell — PC host (WiVRn server). lyra has no joe
  # user; headset input goes to media, the autologin TV-session user.
  ft.frameShell = {
    enable = true;
    inputUsers = [ "media" ];
  };
  ft.gpu.enable = true;
  ft.tailscale = {
    enable = true;
    useSSH = true;
  };
  # The ft CLI helper (just-recipe wrapper) — was never enabled here, unlike
  # strix/brigid/template, so the `ft` command didn't exist on lyra at all.
  ft.cli.enable = true;
  # System Flatpak service + Flathub remote. Discover is enabled as the GUI
  # frontend since ft.plasma is active; the media user's per-user Flatpak
  # list (RetroDECK) lives in users/media.
  ft.flatpak = {
    enable = true;
    frontend.enable = true;
  };
  # sops via the SSH host key (&lyra) only for now. TPM enrollment was never
  # completed (&lyra_tpm in .sops.yaml is still a placeholder), and useTPM
  # requires /var/lib/sops-nix/key.txt to exist unconditionally once set —
  # with no TPM identity enrolled, that file never materializes and
  # sops-install-secrets fails outright even though the SSH host key alone is
  # sufficient. Re-enable once TPM enrollment is actually done: generate the
  # sealed key via age-plugin-tpm, put the real pubkey into .sops.yaml's
  # &lyra_tpm, run sops updatekeys, then flip this back on.
  ft.sops = {
    enable = true;
    useTPM = false;
  };

  # --- GITOPS (pull-based deploys via comin) ---
  # comin polls this repo and deploys lyra's own nixosConfiguration:
  #   * main           -> `switch` (permanent), and
  #   * testing-lyra    -> `test` (ephemeral; reverted on reboot) — the "try it on
  #     lyra first, then promote" lane.
  # ft-home is a public repo, so the remote is polled anonymously (no tokenSecret,
  # hence no sops credential to provision). signingKeys is intentionally left empty
  # for now — comin will deploy unsigned commits and warn; harden with a trusted
  # GPG key once one is set up. NOTE: comin only converges lyra once this config
  # (with ft.gitops) is present on `main`; until then it has nothing to deploy.
  ft.gitops = {
    enable = true;
    deployBranch = "main";
    # First-time activation of media's standalone Home Manager config (whose
    # own ft.gitops then keeps it in sync); a no-op once media has a profile.
    homeUsers = [ "media" ];
    # Promote each successful deployBranch switch into /nix/var/nix/profiles/system
    # (the bootloader default). Without it that profile stays at whatever was
    # last installed by hand, and Jovian's steamos-update stub — which compares
    # the booted kernel against that profile's — reports a pending "reboot to
    # update" in Steam's Settings → System that no reboot ever clears.
    autoPromote.enable = true;
    remotes = [
      {
        name = "github";
        url = "https://github.com/track-prepped-68-Corolla/ft-home.git";
      }
    ];
  };

  ft.diskBtrfs = {
    enable = true;
    device = "/dev/disk/by-id/nvme-TWSC_TSC3AN512-F1Q20S_TTSMA264FX01438";
    confirmDevice = "/dev/disk/by-id/nvme-TWSC_TSC3AN512-F1Q20S_TTSMA264FX01438";
  };

  # Hardware report. Wired ahead of time so `ft generate-facts lyra <ip>` is the
  # only step needed — the facter module no-ops until var/facter.json exists
  # (guarded by pathExists), so this evaluates cleanly before the file is there.
  ft.facter = {
    enable = true;
    reportPath = ./var/facter.json;
  };

  ft.ssh = {
    enable = true;
    user = "admin";
    authorizedKeys = [
      "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tAAAAIDgZCe1UZA1E7bCpTWz5NUMHlGUq16nOobSJ2LyyZCP2AAAABHNzaDo= track-prepped-68-Corolla@protonmail.com"
    ];
  };

  # HDMI-CEC (AMD iGPU via amdgpu DRM CEC connector) is provided by
  # ft.plasmaBigscreen.cecSupport (default true) for TV remote input.

  ft.core.stateVersion = "25.05";
  nixpkgs.hostPlatform = "x86_64-linux";

  # --- GAMESCOPE SESSION ---
  # Boot straight into Gaming Mode (SteamOS-style) as media. Jovian takes over
  # SDDM autologin (with relogin, so exiting Steam restarts it) and sets
  # defaultSession = gamescope-wayland. Steam's "Switch to Desktop" drops into
  # full Plasma; returning to Gaming Mode goes back via autologin.
  # SponsorBlock (and ad skip/mute) for the YouTube TV app. Pair once after
  # deploy: YouTube -> Settings -> Link with TV code, then over SSH run
  # `sudo ft-isponsorblocktv-pair` and enter the code.
  ft.isponsorblocktv.enable = true;

  # --- ANDROID TV (Waydroid) ---
  # Android TV 16 (WayDroid-ATV, vanilla/no GApps) in a Waydroid container. Apps
  # come from Aurora Store (anonymous Google Play access, e.g. Dropout) and
  # Obtainium (open-source apps straight from their GitHub/GitLab releases);
  # both are installed by ft-waydroid-app on the first session and then update
  # themselves. Each Android app is a non-Steam shortcut in users/media that
  # runs `ft-waydroid-app <android.package>`.
  ft.waydroid = {
    enable = true;
    image = "androidtv";
    # Known image bug: setup otherwise stalls on the Bluetooth-remote pairing
    # screen.
    properties."atv.setup.bt_remote_pairing" = "false";
    apks = [
      (pkgs.fetchurl {
        url = "https://f-droid.org/repo/com.aurora.store_76.apk";
        hash = "sha256-/Zx12Q0PSnwTK5tKWizxmSpF4DuNj/mIt9z7wNssTRE=";
      })
      # versionCode suffix 3 = the x86_64 split APK.
      (pkgs.fetchurl {
        url = "https://f-droid.org/repo/dev.imranr.obtainium.fdroid_23623.apk";
        hash = "sha256-/m/f7IJvUM1WXlSArgUcxYg/xlqy7Inztv2Uny6Nbh8=";
      })
    ];
  };

  ft.jovian = {
    enable = true;
    autoStart = true;
    user = "media";
    desktopSession = "plasma";
  };

  # Decky Loader (Gaming Mode plugin loader). Plugins and themes (e.g. CSS
  # Loader + a Catppuccin theme) are installed from Decky's own store into
  # /var/lib/decky-loader. Decky also needs Steam's CEF remote debugging,
  # enabled for media in users/media (.cef-enable-remote-debugging).
  jovian.decky-loader = {
    enable = true;
    # Run plugins as the Steam user (as SteamOS does with `deck`), not Jovian's
    # default isolated `decky` system user. Plugins resolve ~ to this user's
    # home: as `decky` (home /var/lib/decky-loader) Decky LSFG-VK couldn't see
    # media's Steam library to find Lossless Scaling, and installed its `~/lsfg`
    # launcher where media's games can't reach it.
    user = "media";
  };

  # Keep Gaming Mode's colors stable when the cursor auto-hides. gamescope
  # composites on the GPU (applying its color pipeline in a shader) only while
  # something forces it — e.g. a visible cursor. Once the cursor hides
  # (--hide-cursor-delay 3000 in gamescope-session), it switches to direct
  # scanout, which relies on AMD's KMS color properties; the stock kernel
  # doesn't expose those, so the color transform is dropped and the picture
  # visibly shifts. Forcing composition keeps one color path at all times, at
  # the cost of a composite pass per frame. gamescope runs every *.lua in
  # /etc/gamescope/scripts at startup. Setting the convar once isn't enough:
  # Steam writes the GAMESCOPE_COMPOSITE_FORCE root-window atom after startup,
  # and gamescope copies that atom into composite_force, resetting it. So
  # re-assert it after every paint (a single boolean check once it's set).
  environment.etc."gamescope/scripts/90-force-composite.lua".text = ''
    gamescope.convars.composite_force.value = true

    gamescope.hook("OnPostPaint", function()
      if not gamescope.convars.composite_force.value then
        gamescope.convars.composite_force.value = true
      end
    end)
  '';

  # No-op rebuild trigger: bump the value to force a new system closure (e.g.
  # to exercise comin's deploy + ft.gitops.autoPromote) without changing any
  # behaviour. Nothing reads this file.
  environment.etc."ft-rebuild-marker".text = "1\n";
}
