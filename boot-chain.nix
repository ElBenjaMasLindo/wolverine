# Cadena De Arranque Firmada Y Entry De Firmware Aparte
#
# Shim (Firma Microsoft) -> Grub (Firma Fedora) -> Nuestro Kernel (Firma Universal
# Blue, Aceptado Gracias A La MOK). Nada Se Firma Localmente: shim Y grub Bajan
# Byte-A-Byte De Fedora.
#
# El "instalador" Copia Esos Bytes Y Nuestro bzImage/initrd/grub.cfg A La ESP Y
# Crea Un Entry De Firmware. Es Un Script, No Un Binario EFI, Para No Meter Otro
# Artefacto Sin Firmar En La Cadena Medida Por EAC.
#
# Los Archivos Van A <ESP>/EFI/wolverine/. Grub Lee Su cfg Del Mismo Lado Del
# shim ($prefix = Directorio De grubx64.efi), Asi Que No Hace Falta Un prefix.
{
  lib,
  pkgs,
  src,
  kernelImage,
  initrd,
  initrdSecrets ? null,
  kernelParams,
  label ? "NixOS EAC",
}:

let
  unpackRpm =
    name: rpm:
    pkgs.stdenvNoCC.mkDerivation {
      inherit name;
      dontUnpack = true;
      nativeBuildInputs = [
        pkgs.rpm
        pkgs.cpio
      ];
      installPhase = ''
        runHook preInstall
        rpm2cpio ${rpm} | cpio -idm --quiet
        mkdir $out
        # Los RPM Traen usr/lib/efi/<paquete>/<version>/EFI/...; Este Globo Salta La
        # Capa De Version Para Que $out/EFI/... Coincida Con efiFiles.
        cp -a usr/lib/efi/*/*/. $out/
        runHook postInstall
      '';
      dontFixup = true;
    };

  shim = unpackRpm "shim" (pkgs.fetchurl src.shim);
  grub = unpackRpm "grub" (pkgs.fetchurl src.grub);

  efiFiles = [
    "${shim}/EFI/fedora/shimx64.efi"
    "${shim}/EFI/fedora/mmx64.efi"
    "${grub}/EFI/fedora/grubx64.efi"
  ];

  grubCfg = pkgs.writeText "grub-eac.cfg" ''
    set timeout=${toString 3}
    # Grub Carga Sus Modulos Y El cfg Segun $prefix. Fedora Lo Compila a
    # /EFI/fedora; Como Nuestro Entry Apunta A /EFI/wolverine, Se Lo Fijamos
    # Para No Depender De Un grub.cfg De Fedora En El Disco.
    set prefix=($root)/EFI/wolverine
    menuentry '${label}' {
      linux /EFI/wolverine/bzImage ${lib.concatStringsSep " " kernelParams}
      initrd /EFI/wolverine/initrd
    }
  '';

in
pkgs.writeShellApplication {
  name = "wolverine-install";
  runtimeInputs = [
    pkgs.efibootmgr
    pkgs.coreutils
  ];
  text = ''
    set -euo pipefail
    esp="''${1:-/boot}"
    dir="$esp/EFI/wolverine"
    install -d -m0755 "$dir"
    ${lib.concatMapStringsSep "\n" (f: ''install -m0644 ${f} "$dir/${baseNameOf f}"'') efiFiles}
    install -m0644 ${kernelImage} "$dir/bzImage"
    install -m0644 ${initrd} "$dir/initrd"
    ${lib.optionalString (initrdSecrets != null) ''
      install -m0400 ${initrdSecrets} "$dir/initrd-secrets"
    ''}
    install -m0644 ${grubCfg} "$dir/grub.cfg"
    # Entry De Firmware Que Arranca Nuestro shim, Que Carga grub Del Mismo Dir.
    if efibootmgr | grep -q "${label}"; then
      echo "wolverine: entry de firmware ya existe"
    else
      # || true: Si El Firmware No Deja Crear Entries (Lenovo), El Entry Se Da De
    # Alta A Mano Desde La BIOS Una Vez Y El Build No Debe Fallar Por Eso.
    efibootmgr --create --label "${label}" \
      --loader '\EFI\wolverine\shimx64.efi' --unicode || true
    fi
  '';
}
