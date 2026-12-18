# Cadena De Arranque Firmada, Dentro Del Entry De Firmware Que Ya Existe
#
# Shim (Firma Microsoft) -> Grub (Firma Fedora) -> Nuestro Kernel (Firma Universal
# Blue, Aceptado Gracias A La MOK). Nada Se Firma Localmente: shim Y grub Bajan
# Byte-A-Byte De Fedora.
#
# El firmware de esta Legion (INSYDE) NO deja crear entries nuevos (efibootmgr
# rc=5). Pero SI carga el archivo de un entry que ya conoce: "Linux Boot Manager"
# -> \EFI\systemd\systemd-bootx64.efi. Escribimos ahi El shim (que viene siendo
# ese archivo) y ponemos grub/x64 al lado, con el grub.cfg al lado. Mismo path
# que El firmware ya bootea: cero NVRAM, cero BIOS.
#
# El Sistema Normal Queda Intacto: sus .conf en /boot/loader/entries/ y su kernel
# siguen ahi; para usarlo, F12 -> disco (o reinstalar systemd-boot con un rebuild).
{
  lib,
  pkgs,
  src,
  kernelImage,
  initrd,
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

  # Lo Que shim Carga Segun $prefix Del Dir Donde Vive (Fedora: /EFI/fedora).
  # Nuestro Dir Es /EFI/systemd; shim busca <dir>/{grubx64,mmx64}.efi Por Nombre
  # Fijo, Asi Que Alcanza Con Poner Los Archivos Ahi. No Usamos El Nombre
  # systemd-bootx64.efi Para grub (shim No Lo Busca Con Ese Nombre).
  efiFiles = [
    "${shim}/EFI/fedora/shimx64.efi" # -> $esp/EFI/systemd/systemd-bootx64.efi (lo Que El Firmware Carga)
    "${shim}/EFI/fedora/mmx64.efi" # -> $esp/EFI/systemd/mmx64.efi (MokManager)
    "${grub}/EFI/fedora/grubx64.efi" # -> $esp/EFI/systemd/grubx64.efi (lo Que Carga shim)
  ];

in
pkgs.writeShellApplication {
  name = "wolverine-install";
  runtimeInputs = [
    pkgs.coreutils
  ];
  text = ''
    set -euo pipefail
    # Args: Toplevel Que Se Instala (Lo Pasa switch-to-configuration) Y Monta De La ESP.
    toplevel="''${1:?falta el toplevel}"
    esp="''${2:-/boot}"
    dir="$esp/EFI/systemd"
    # init= Es El Del Closure De La Rama EAC: En El Toplevel Base Vive En
    # specialisation/eac; En El Toplevel Eac Es El Mismo. Se Resuelve Al
    # Instalar (No Al Construir) Para Que Cambiar Con --specialisation Eac
    # Actualice El Grub.cfg Sin Ciclo De Derivacion.
    init="$toplevel/specialisation/eac/init"
    [ -e "$init" ] || init="$toplevel/init"
    [ -e "$init" ] || { echo "nixos-init no encontrado en $toplevel" >&2; exit 1; }
    install -d -m0755 "$dir"
    # shim Toma El Nombre Que El Firmware Ya Carga (systemd-bootx64.efi);
    # grub/mm Conservan Su Nombre Porque shim Los Busca Asi.
    install -m0644 ${builtins.head efiFiles} "$dir/systemd-bootx64.efi"
    install -m0644 ${lib.elemAt efiFiles 1} "$dir/mmx64.efi"
    install -m0644 ${lib.elemAt efiFiles 2} "$dir/grubx64.efi"
    install -m0644 ${kernelImage} "$dir/bzImage"
    install -m0644 ${initrd} "$dir/initrd"
    cat > "$dir/grub.cfg" <<EOF
    set timeout=0
    # Grub Carga Sus Modulos Y El cfg Segun \$prefix. Fedora Lo Compila a
    # /EFI/fedora; Como Vivimos En /EFI/systemd, Se Lo Fijamos Para No Depender
    # De Un grub.cfg De Fedora En El Disco.
    set prefix=(\$root)/EFI/systemd
    menuentry '${label}' {
      linux /EFI/systemd/bzImage init=$init ${lib.concatStringsSep " " kernelParams}
      initrd /EFI/systemd/initrd
    }
    EOF
  '';
}
