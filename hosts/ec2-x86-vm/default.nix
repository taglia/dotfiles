{ lib, modulesPath, ... }:

{
  imports = [
    "${modulesPath}/virtualisation/amazon-image.nix"
    ../../modules/nixos/base.nix
  ];

  # Bootloader (UEFI / systemd-boot). Lives with the host because it's tied to
  # how this specific machine boots.
  boot.loader.systemd-boot.enable = false;
  boot.loader.efi.canTouchEfiVariables = false;

  # SSH is reachable from the Internet and wheel has passwordless sudo, so a
  # guessed password would mean root: accept keys only. Keyboard-interactive has
  # to go too, since PAM would still offer a password prompt through it.
  services.openssh.settings = {
    PasswordAuthentication = false;
    KbdInteractiveAuthentication = false;
    # amazon-image.nix allows root in with the EC2 key pair, and re-adds that
    # key at boot if root's authorized_keys is missing. Use sudo instead.
    PermitRootLogin = lib.mkForce "no";
  };

  # The NixOS release this machine was first installed from. Leave it alone even
  # as the flake's nixpkgs moves forward.
  system.stateVersion = "26.05";
}
