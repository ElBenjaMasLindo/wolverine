# Cadena De Arranque Firmada, En La ESP
#
# Shim (Firma Microsoft) -> Grub (Firma Fedora) -> Nuestro Kernel (Firma Universal
# Blue, Aceptado Gracias A La MOK). Nada Se Firma Localmente: shim Y grub Bajan
# Byte-A-Byte De Fedora.
#
# Dos Modos De Instalacion (mode):
# - "replace-systemd-boot" (default): el firmware del Legion (INSYDE) NO deja crear
#   entries nuevos (efibootmgr rc=5) pero SI carga \EFI\systemd\systemd-bootx64.efi.
#   Escribimos ahi El shim y ponemos grub/mm/bzImage/initrd/grub.cfg al lado. Cero
#   NVRAM. El Sistema Normal Queda Intacto (sus .conf en /boot/loader/entries/ siguen
#   ahi; para usarlo, F12 -> disco o reinstalar systemd-boot con un rebuild).
# - "efi-entry": firmware con NVRAM libre. Los Archivos Van A <ESP>/EFI/wolverine/ y
#   se crea un entry de firmware (efibootmgr) que arranca nuestro shim. NO se toca
#   systemd-boot.
{
  lib,
  pkgs,
  src,
  kernelImage,
  initrd,
  kernelParams,
  mode ? "replace-systemd-boot",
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
  # shim busca <dir>/{grubx64,mmx64}.efi Por Nombre Fijo.
  efiFiles = [
    "${shim}/EFI/fedora/shimx64.efi" # -> systemd-bootx64.efi (replace) o shimx64.efi (efi-entry)
    "${shim}/EFI/fedora/mmx64.efi" # -> mmx64.efi (MokManager)
    "${grub}/EFI/fedora/grubx64.efi" # -> grubx64.efi (lo Que Carga shim)
  ];

  isEfiEntry = mode == "efi-entry";
  dirName = if isEfiEntry then "wolverine" else "systemd";
  shimName = if isEfiEntry then "shimx64.efi" else "systemd-bootx64.efi";
  shimPath = "/EFI/${dirName}";
  shimLoader = if isEfiEntry then ''\EFI\wolverine\shimx64.efi'' else ''\EFI\systemd\systemd-bootx64.efi'';

in
assert lib.assertMsg (
  mode == "replace-systemd-boot" || mode == "efi-entry"
) "wolverine: boot.mode debe ser replace-systemd-boot o efi-entry";
pkgs.writeShellApplication {
  name = "wolverine-install";
  runtimeInputs = [
    pkgs.coreutils
  ]
  ++ lib.optional isEfiEntry pkgs.efibootmgr;
  text = ''
    set -euo pipefail
    # Args: Toplevel Que Se Instala (Lo Pasa switch-to-configuration) Y Monta De La ESP.
    toplevel="''${1:?falta el toplevel}"
    esp="''${2:-/boot}"
    dir="$esp/EFI/${dirName}"
    # init= Es El Del Closure De La Rama EAC: En El Toplevel Base Vive En
    # specialisation/eac; En El Toplevel Eac Es El Mismo. Se Resuelve Al
    # Instalar (No Al Construir) Para Que Cambiar Con --specialisation Eac
    # Actualice El Grub.cfg Sin Ciclo De Derivacion.
    init="$toplevel/specialisation/eac/init"
    [ -e "$init" ] || init="$toplevel/init"
    [ -e "$init" ] || { echo "nixos-init no encontrado en $toplevel" >&2; exit 1; }
    install -d -m0755 "$dir"
    install -m0644 ${builtins.head efiFiles} "$dir/${shimName}"
    install -m0644 ${lib.elemAt efiFiles 1} "$dir/mmx64.efi"
    install -m0644 ${lib.elemAt efiFiles 2} "$dir/grubx64.efi"
    install -m0644 ${kernelImage} "$dir/bzImage"
    install -m0644 ${initrd} "$dir/initrd"
    cat > "$dir/grub.cfg" <<EOF
    set timeout=0
    # Grub Carga Sus Modulos Y El cfg Segun \$prefix. Fedora Lo Compila a
    # /EFI/fedora; Se Lo Fijamos A Nuestro Dir Para No Depender De Un grub.cfg De
    # Fedora En El Disco.
    set prefix=(\$root)${shimPath}
    menuentry '${label}' {
      linux ${shimPath}/bzImage init=$init ${lib.concatStringsSep " " kernelParams}
      initrd ${shimPath}/initrd
    }
    EOF
    ${lib.optionalString isEfiEntry ''
      # Entry De Firmware Que Arranca Nuestro shim, Que Carga grub Del Mismo Dir.
      if efibootmgr | grep -q "${label}"; then
        echo "wolverine: entry de firmware ya existe"
      else
        efibootmgr --create --label "${label}" \
          --loader '${shimLoader}' --unicode || true
      fi
    ''}
  '';
}
