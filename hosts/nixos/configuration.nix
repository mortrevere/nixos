{ lib, pkgs, ... }:

{
  imports = [
    ../../modules/base.nix
    ../../modules/laptop.nix
    ../../modules/features/k3s-local.nix
    ../../modules/features/keyd-external75.nix
    ../../modules/features/keyd-cherry.nix
    ../../modules/features/yubikey.nix
    ./hardware-configuration.nix

    # Hyprlock uses fprintd directly. Let PAM services opt in individually.
    {
      options.security.pam.services = lib.mkOption {
        type = lib.types.attrsOf (
          lib.types.submodule {
            fprintAuth = lib.mkDefault false;
          }
        );
      };
    }
  ]
  ++ (if builtins.pathExists ./private.nix then [ ./private.nix ] else [ ]);

  # Broadcom ControlVault 3 (0a5c:5843).
  services.fprintd = {
    enable = true;
    tod = {
      enable = true;
      driver = pkgs.libfprint-2-tod1-broadcom;
    };
  };
  services.udev.packages = [ pkgs.libfprint-2-tod1-broadcom ];

  hardware.yubikey = {
    enable = true;
    enableGnupgScdaemonWorkaround = true;
  };
}
