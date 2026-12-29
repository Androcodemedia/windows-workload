{
  description = "Minimal NixOS rootfs tarball for Droidspaces (aarch64)";

  # The upstream Droidspaces flake referenced by its docs is not present in
  # ravindu644/Droidspaces-OSS yet, so this flake builds the equivalent
  # minimal container tarball directly from nixpkgs.
  inputs = {
    # Current nixpkgs: systemd 260, needs kernel >= 5.10.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # Pinned by the Droidspaces docs for systemd 259 (kernel 5.4-5.9).
    nixpkgs-v259.url = "github:NixOS/nixpkgs/b86751bc4085f48661017fa226dee99fab6c651b";
    # NixOS 25.05 ships systemd 257, for kernels older than 5.4.
    nixpkgs-v257.url = "github:NixOS/nixpkgs/nixos-25.05";
  };

  outputs = { self, nixpkgs, nixpkgs-v259, nixpkgs-v257 }:
    let
      system = "aarch64-linux";
      mkTarball = pkgsSrc:
        (pkgsSrc.lib.nixosSystem {
          inherit system;
          modules = [
            "${pkgsSrc}/nixos/modules/virtualisation/lxc-container.nix"
            "${pkgsSrc}/nixos/modules/profiles/minimal.nix"
            ({ pkgs, lib, ... }: {
              boot.isContainer = true;
              networking.hostName = "nixos-droidspaces";
              networking.useDHCP = true;

              # Root password is "root"; change it after first boot.
              users.users.root.initialHashedPassword = lib.mkForce
                "$6$droidspaces$7kToCJ7z7FheJMLRQ6f4a/DJggFrUrIPAmVdDUdyXZKms01g4fGcJyPU2AOUBg/wxVsyVyqhz8G2auCq1FEJ40";
              services.openssh = {
                enable = true;
                settings.PermitRootLogin = "yes";
              };

              environment.systemPackages = with pkgs; [ curl git htop ];

              system.stateVersion = "25.05";
            })
          ];
        }).config.system.build.tarball;
    in
    {
      packages.${system} = {
        minimal = mkTarball nixpkgs;
        minimal-with-systemd-v259 = mkTarball nixpkgs-v259;
        minimal-with-systemd-v257 = mkTarball nixpkgs-v257;
        minimal-with-pinned-systemd-v257 = mkTarball nixpkgs-v257;
        default = mkTarball nixpkgs-v257;
      };
    };
}
