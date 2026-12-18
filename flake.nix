# Flake De Wolverine: Arrancar NixOS En Un Kernel Firmado Por Universal Blue
# Para Cumplir Con EAC Linux v2 (Fortnite) Sin Tocar El Sistema Normal.
#
# Expone nixosModules.default (generico) Y nixosModules.<pc> (presets De hosts/).
# En nixos-config Solo Se Agrega El Input Y Se Importa, Mas Las Opciones Del Pc.
#
# Estructura:
#   flake.nix            Este Archivo
#   module.nix           El Modulo NixOS (opciones wolverine.* + specialisation eac)
#   hosts/<pc>.nix       Presets Por PC (gpu, iommu, boot.mode, label) -> nixosModules.<pc>
#   sources.nix          Artefactos Firmados Fijados Por Hash (kernel, NVIDIA, shim, grub)
#   vendor-kernel.nix    Kernel Firmado De Bazzite Empaquetado Como boot.kernelPackages
#   nvidia.nix           Modulos NVIDIA Open Firmados + Userspace
#   boot-chain.nix       Instalador De La Cadena (shim, grub, kernel, initrd, grub.cfg)
#   check.nix            Comando wolverine-check
#   ublue-kernel-mok.der CA De Universal Blue (MOK)

{
  description = "Kernel firmado de Bazzite para EAC Linux v2 en NixOS";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs =
    { self, nixpkgs }:
    let
      lib = nixpkgs.lib;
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

      baseModule = import ./module.nix {
        inherit kernelFor lib;
      };

      # Un Modulo Por Cada hosts/<pc>.nix: Importa El Default Y Aplica El Preset.
      hostFiles = lib.filterAttrs (
        n: t: t == "regular" && lib.hasSuffix ".nix" n
      ) (builtins.readDir ./hosts);

      mkHostModule = fileName: {
        imports = [
          baseModule
          (import ./hosts/${fileName})
        ];
      };
      hostModules = lib.mapAttrs' (
        n: _:
        lib.nameValuePair (lib.removeSuffix ".nix" n) (mkHostModule n)
      ) hostFiles;

    in
    {
      nixosModules = { default = baseModule; } // hostModules;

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
