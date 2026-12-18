{ config, inputs, lib, pkgs, pkgs-unstable, ... }:
let
  # The pinned Nixpkgs still ships Rider 2026.2.4, which is blocked by its advisory.
  rider = pkgs.rider.overrideAttrs (old: rec {
    version = "2026.3.0.2";
    src = pkgs.fetchurl {
      url = "https://download.jetbrains.com/rider/JetBrains.Rider-${version}.tar.gz";
      hash = "sha256-0+hDE1lw1IxYAzaQIpv1llSXq1seEbrBuecHQyMiA7c=";
    };
    # Match the upstream packaging fix: https://github.com/NixOS/nixpkgs/pull/593357
    # Azure Artifacts authentication through MSAL is only enabled on Windows.
    postInstall = (old.postInstall or "") + ''
      rm -f "$out"/rider/lib/ReSharperHost/linux-*/libmsalruntime.so \
        "$out"/rider/lib/ReSharperHost/runtimes/linux-*/native/libmsalruntime.so
    '';
    # The Android debugger agent gets liblog from Android.
    autoPatchelfIgnoreMissingDeps = (old.autoPatchelfIgnoreMissingDeps or []) ++ [ "liblog.so" ];
    meta = builtins.removeAttrs old.meta [ "knownVulnerabilities" ];
  });

  dotnetSdk = pkgs.dotnetCorePackages.combinePackages [
    pkgs.dotnet-sdk_11
    pkgs.dotnet-sdk_10
  ];

  initialDmsSettings = pkgs.writeText "framework-dms-settings.json" (builtins.toJSON {
    lockBeforeSuspend = true;
    acLockTimeout = 300;
    batteryLockTimeout = 300;
  });
in
{
  imports = [
    ../common.nix
    ../programs/msp-wine.nix
    ../programs/slack.nix
  ];

  local.niri.keyboardLayout = "us,dk";
  local.niri.extraBinds = ''
    Mod+Alt+Space { switch-layout "next"; }
  '';

  home.packages = with pkgs; [
    powershell
    sops
    pulumi-bin
    terraform
    argocd
    pkgs-unstable.freelens-bin
    rider
    dotnetSdk
    dbeaver-bin
    # TinyRDM's native Wayland backend renders a broken layout under niri.
    (symlinkJoin {
      name = "tiny-rdm-x11";
      paths = [ tiny-rdm ];
      nativeBuildInputs = [ makeWrapper ];
      postBuild = ''
        wrapProgram $out/bin/tiny-rdm --set GDK_BACKEND x11
      '';
    })
    charles
  ];

  home.sessionVariables.DOTNET_ROOT = "${dotnetSdk}/share/dotnet";

  # Install the integration; DMS Settings owns its toggle and bar placement.
  programs.dank-material-shell.plugins.dankscale = {
    enable = true;
    src = inputs.dms-dankscale;
  };

  # Seed first-login defaults without making DMS's settings file read-only.
  # Later changes made in DMS Settings survive rebuilds.
  home.activation.seedDmsSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    settingsFile="${config.xdg.configHome}/DankMaterialShell/settings.json"
    if [ ! -e "$settingsFile" ] && [ ! -L "$settingsFile" ]; then
      run ${pkgs.coreutils}/bin/install -Dm600 ${initialDmsSettings} "$settingsFile"
    fi
  '';

  home.stateVersion = "26.05";
}
