# =============================================================================
# media — Home Manager Configuration
# =============================================================================
#
# Discovered by lib/generator.nix at users/media/default.nix.
# Intended for the lyra media PC autologin session.
# =============================================================================
{ config, pkgs, ... }:

let
  # Fetch a SteamGridDB image by its CDN path, pinned by hash, so no image
  # files are committed to the repo.
  steamGridDB =
    path: hash:
    pkgs.fetchurl {
      url = "https://cdn2.steamgriddb.com/${path}";
      inherit hash;
    };
in
{
  imports = [
    ../../modules/home
  ];

  # --- IDENTITY ---
  home.username = "media";
  ft.core.stateVersion = "25.05";

  # --- KIOSK: no screen lock, no auto-suspend ---
  # media has no password and logs in automatically; the idle screen locker
  # would otherwise demand a password nobody has, effectively logging the TV out.
  # Auto-suspend is disabled too — a media PC/TV session shouldn't nap mid-idle
  # (e.g. during video playback with no input) the way a laptop would.
  ft.plasmaManager.enable = true;
  programs.plasma.kscreenlocker = {
    autoLock = false;
    lockOnResume = false;
  };
  programs.plasma.powerdevil.AC.autoSuspend.action = "nothing";

  # --- STEAM BACKGROUND AUTOSTART (desktop mode) ---
  # lyra boots into Jovian Gaming Mode; Plasma is only reached via Steam's
  # "Switch to Desktop". Like a Steam Deck's desktop mode, start Steam minimized
  # to the tray so Steam Input's Desktop Layout drives the controller as a
  # mouse/keyboard, instead of relaunching Big Picture on top of the desktop.
  xdg.configFile."autostart/steam-bigpicture.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=Steam
    Exec=steam -silent
    Terminal=false
    X-GNOME-Autostart-enabled=true
  '';

  # --- WEBAPPS ---
  # Jellyfin has a native client (the "Jellyfin" non-Steam shortcut below);
  # jellyfin-web is the browser version, where plugins that extend the web UI
  # (Jellyfin Enhanced's Seerr search) work.
  ft.webapps = {
    enable = true;
    apps.youtube = {
      name = "YouTube";
      url = "https://www.youtube.com/tv";
      # Brave Origin: its built-in Shields (uBlock Origin-style rules) are the
      # ad blocking for the TV UI; sponsors are skipped by ft.isponsorblocktv
      # on lyra.
      browser = "brave-origin";
      categories = [
        "AudioVideo"
        "Video"
      ];
      # youtube.com/tv only serves the TV ("leanback") UI to TV-like user
      # agents; a desktop Chromium UA gets bounced back to the normal site.
      # YouTube changes which UAs it accepts — swap this string if it stops
      # working.
      extraArgs = [
        "--start-fullscreen"
        "--user-agent=Mozilla/5.0 (PS4; Leanback Shell) Gecko/20100101 Firefox/65.0 LeanbackShell/01.00.01.75 Sony PS4/ (PS4, , no, CH)"
      ];
    };
    apps.jellyfin-web = {
      name = "Jellyfin (Web)";
      url = "http://localhost:8096";
      browser = "brave-origin";
      categories = [
        "AudioVideo"
        "Video"
      ];
      extraArgs = [ "--start-fullscreen" ];
    };
    # Seerr (lyra's media stack): browse and request shows/movies, which it
    # hands to Sonarr/Radarr. Jellyfin Enhanced's Seerr search works in the
    # browser but not in the Jellyfin desktop client, so it gets its own
    # shortcut below.
    apps.seerr = {
      name = "Seerr";
      url = "http://localhost:5055";
      browser = "brave-origin";
      categories = [
        "AudioVideo"
        "Video"
      ];
      extraArgs = [ "--start-fullscreen" ];
    };
  };

  # --- STEAM LIBRARY: NON-STEAM SHORTCUTS ---
  # Declarative non-Steam shortcuts (steam-config-nix), so they show up in
  # Gaming Mode's library. Shortcut IDs derive from the name: renaming one makes
  # Steam treat it as a new game (set `seed` to the old name to keep it).
  # Steam Input template: steam-config-nix can't set it, so pick "Web Browser"
  # once in Steam (Controller settings for the shortcut); it persists across
  # rebuilds because the shortcut ID is stable.
  ft.steamConfig.enable = true;
  programs.steam.config.nonSteamApps."YouTube" = {
    # ft-webapp-youtube is installed by ft.webapps above.
    target = "${config.home.profileDirectory}/bin/ft-webapp-youtube";
    # Library artwork from SteamGridDB ("YouTube (Website)", game 36663).
    artwork = {
      cover = steamGridDB "grid/b4c77e5ea1c199ea6a3e78f366287262.png" "sha256-rnS19/Q9x9+Y+ZlUe9UjsWXB2nwOOtzfFPiIRXXO0CA=";
      header = steamGridDB "grid/786929ce1b2e187510aca9b04a0f7254.jpg" "sha256-Get/Pkv27OO9xlBb/x85j6dqerLPiwl+sUcHulrlfyc=";
      hero = steamGridDB "hero/5a1434df03dd6a92adda40a337914256.png" "sha256-OA5gvjqE1kre6EpF0FfIYGQ6ztMUbbR5YokD0GJSTnM=";
      logo = steamGridDB "logo/9270ed65887df039e9270acf3e6d083a.png" "sha256-MkaFUwBWx1Uje4v8DuokC3pMq02ijsdZ+dGQx+OGzok=";
      icon = steamGridDB "icon/fee63dbf9ecae028b17151670b5945ff.png" "sha256-vtE7vowTGCApF/iWYGAw6ABwvrN/xVQmpCOFoTKpFLA=";
    };
  };
  # Jellyfin Desktop: native client (mpv playback, so hardware decoding and
  # direct play instead of server transcodes) in its 10-foot TV layout. The
  # server is vm-komodo's Jellyfin at http://home/jellyfin over the tailnet;
  # pick it once on first launch. Steam Input template: "Web Browser" (set once
  # in Steam, like YouTube).
  programs.steam.config.nonSteamApps."Jellyfin" = {
    target = pkgs.jellyfin-desktop;
    args = [
      "--tv"
      "--fullscreen"
    ];
  };
  # Jellyfin in the browser: Jellyfin Enhanced's Seerr search (request from
  # Jellyfin's own search) works here, unlike in the desktop client. Playback
  # is the browser's, so more formats get transcoded than in the native app.
  programs.steam.config.nonSteamApps."Jellyfin (Web)" = {
    target = "${config.home.profileDirectory}/bin/ft-webapp-jellyfin-web";
  };
  # Seerr: request shows/movies for Sonarr/Radarr from the couch.
  # Steam Input template: "Web Browser" (set once in Steam, like YouTube).
  programs.steam.config.nonSteamApps."Seerr" = {
    # ft-webapp-seerr is installed by ft.webapps above.
    target = "${config.home.profileDirectory}/bin/ft-webapp-seerr";
  };
  # Xbox Cloud Gaming (Game Pass streaming) and Xbox home-console streaming
  # via Greenlight, an open-source controller-friendly client. Unofficial: a
  # change on Microsoft's side can break it until upstream and nixpkgs update.
  programs.steam.config.nonSteamApps."Xbox Cloud Gaming" = {
    target = pkgs.greenlight-stream;
    # Library artwork from SteamGridDB ("Xbox Cloud Gaming (xCloud)", game 5302079).
    artwork = {
      cover = steamGridDB "grid/8a0657375c4d4024a7d9d5cc84b3c490.png" "sha256-PF3V/Mmd7qNDLe5v+DaBE70InW+ceivkmVoj5GBnuGk=";
      header = steamGridDB "grid/2b16dcbe37a15a4932affb27447d7e21.png" "sha256-jk//X7BcqKYmyzrCVKrVHATj+6/lmoXZVb4YArZzT/s=";
      hero = steamGridDB "hero/f6ba16107e08c04fc684308ab18d207a.png" "sha256-5Rq4nVjSOzGtqWrm6/vDzpwYZyAvrTsS8JRpqVgvFZ0=";
      logo = steamGridDB "logo/e3667b435e999b653dba291634579db1.png" "sha256-CcGSfVvhJ/dB0WEqPzVFsR4+05ox2ZupN43sMQcm+2I=";
      icon = steamGridDB "icon/164f545c22e17e5e9298b1c84b9e3e1e.png" "sha256-86NVZgWvzl2TZmN0pCK4SDmuHU9bYGpyTB57Y8v0Va4=";
    };
  };
  # Android TV apps (ft.waydroid on lyra). ft-waydroid-app is on the system
  # PATH, which this standalone Home Manager config can't reference by store
  # path. Install each app once from Aurora Store (open the full Android UI with
  # `ft-waydroid-app` and no argument), then its shortcut launches it directly.
  programs.steam.config.nonSteamApps."Dropout" = {
    target = "/run/current-system/sw/bin/ft-waydroid-app";
    args = [ "com.collegehumor.chdropout" ];
    # Library artwork from SteamGridDB ("Dropout (Website)", game 5359704).
    artwork = {
      cover = steamGridDB "grid/9f28797679adfa72bdbcada10625b6ec.png" "sha256-U2aIYuBSmtxoavc4sgH6BKhVbg+NT6MG/BTnKc1l9Lc=";
      header = steamGridDB "grid/7c27c0e161846cb63ca168c5230cbba8.png" "sha256-semC6+TIsWLRSfHCUIwobhkY3HQwPykfPnFeLQyIVKw=";
      hero = steamGridDB "hero/6371bfdb2dcbb63dcd363fb19c1d4718.png" "sha256-Cubdmo3u8gxWEQGmqO4BmsjO7fxOndpogi2NybrtGjA=";
      logo = steamGridDB "logo/cf07d2c050178ace5c71cc0e05891088.png" "sha256-9T00r4HqhOHdxur3FO6KCMQHT6nBBjx9tDkuRU8GHsc=";
      icon = steamGridDB "icon/b5577aba45689865029e06cbcfed73ca.png" "sha256-msWcUxa4/cS8NFtNItktNbXx9nIZs03/NApwdaoQ0W4=";
    };
  };
  # The full Android TV UI, for installing apps from Aurora Store / Obtainium.
  programs.steam.config.nonSteamApps."Android TV" = {
    target = "/run/current-system/sw/bin/ft-waydroid-app";
  };
  # Reboot straight into the UEFI firmware setup from Gaming Mode.
  # logind lets the active local session set the firmware-setup flag and
  # reboot without a password, which media's autologin session is.
  programs.steam.config.nonSteamApps."Reboot to UEFI" = {
    target = pkgs.writeShellScriptBin "reboot-to-uefi" ''
      exec ${pkgs.systemd}/bin/systemctl reboot --firmware-setup
    '';
    # Plain generated artwork (ImageMagick): Atkinson Hyperlegible Bold on
    # Catppuccin Mocha (base #1e1e2e, text #cdd6f4, mauve #cba6f7 accent).
    artwork = {
      cover = ./artwork/reboot-to-uefi/cover.png;
      header = ./artwork/reboot-to-uefi/header.png;
      hero = ./artwork/reboot-to-uefi/hero.png;
      logo = ./artwork/reboot-to-uefi/logo.png;
      icon = ./artwork/reboot-to-uefi/icon.png;
    };
  };

  # --- DECKY LOADER ---
  # Decky (jovian.decky-loader on lyra) injects into Steam's UI over CEF remote
  # debugging, which Steam only turns on when this marker file exists
  # (~/.steam/steam is a symlink to ~/.local/share/Steam). Jovian leaves it to
  # the user because removing the file does not turn debugging back off. The
  # debug port is closed to the LAN by the NixOS firewall, but lyra trusts
  # tailscale0, so tailnet peers may be able to reach it.
  home.file.".local/share/Steam/.cef-enable-remote-debugging".text = "";

  # --- FLATPAK: RETRODECK ---
  # Requires the host's ft.flatpak.enable (set on machines/lyra).
  ft.flatpak.enable = true;
  services.flatpak.packages = [ "net.retrodeck.retrodeck" ];

  # --- GITOPS: keep this kiosk profile self-updating ---
  # Tracks the same repo/branch lyra's NixOS side already deploys via comin
  # (see ft.gitops on machines/lyra), so this account's home-manager profile
  # stays in sync with git the same way the system does, without anyone
  # needing to log in and run `home-manager switch` by hand.
  ft.gitops = {
    enable = true;
    remote.url = "https://github.com/track-prepped-68-Corolla/ft-home.git";
    remote.branch = "main";
    repoPath = "/home/media/.local/share/ft-gitops/ft-home";
    flakeAttr = "media@x86_64-linux";
  };
}
