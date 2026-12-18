# Flake De Wolverine: Arrancar NixOS En Un Kernel Firmado Por Universal Blue
# Para Cumplir Con EAC Linux v2 (Fortnite) Sin Tocar El Sistema Normal.
#
# Expone Un nixosModule. En nixos-config Solo Se Agrega El Input Y Se Importa,
# Mas enable = true. Todo Lo Demas Vive Aca.

{
  description = "Kernel firmado de Bazzite para EAC Linux v2 en NixOS";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs =
    { self, nixpkgs }:
    let
      system = "x86_64-linux";
      # Un pkgs Permisivo Para Los Paquetes De Esta Cadena (NVIDIA Es Unfree).
      pkgs = import nixpkgs {
        inherit system;
        config = {
          allowUnfree = true;
          nvidia.acceptLicense = true;
        };
      };

      sources = import ./sources.nix;

      # El Kernel Firmado Y Sus Paquetes, Parametrizado Para Un pkgs Dado (Asi El
      # Modulo Reconstruye Contra El nixpkgs Del Consumidor Y Sobrevive 26.05->26.11).
      kernelFor =
        target:
        let
          kernel = target.callPackage ./vendor-kernel.nix {
            inherit sources;
            kernelPatches = [ ];
          };
          linuxPackages = target.linuxPackagesFor kernel;
        in
        {
          inherit kernel linuxPackages;
          nvidia = target.callPackage ./nvidia.nix { inherit sources linuxPackages; };
        };

    in
    {
      nixosModules.default = import ./module.nix {
        inherit kernelFor;
        lib = nixpkgs.lib;
      };

      # Para Inspeccionar/Buildear La Cadena Sin Tocar El Sistema. (El Instalador
      # Completo Vive En La Specialisation; Aca Solo Kernel Y NVIDIA.)
      packages.${system} =
        let
          k = kernelFor pkgs;
        in
        {
          inherit (k) kernel linuxPackages nvidia;
        };

      formatter.${system} = pkgs.nixfmt;
    };
}
