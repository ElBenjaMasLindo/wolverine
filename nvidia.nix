# Modulos NVIDIA Open Firmados Por Universal Blue + Userspace De La Misma Version
#
# El Kernel Firmado Rechaza Modulos Sin Firma De Su Llave. Universal Blue Compila
# Y Firma Los Modulos De NVIDIA Open Con La Misma MOK Del Kernel; Los Empaquetamos
# Byte-A-Byte. El Userspace Lo Trae nixpkgs (misma version, por el .run oficial),
# Porque NVIDIA Rechaza Modulos De Otra Version Que El Userspace.
{
  lib,
  stdenvNoCC,
  fetchurl,
  rpm,
  cpio,
  kmod,
  xz,
  linuxPackages,
  sources,
}:

let
  inherit (sources) kernel nvidia;

  kmodName = nvidia.kmod nvidia.version;

  # Extrae El Unico RPM De Este Kernel De La Capa Akmods (Que Trae Varios).
  kmodRpm = stdenvNoCC.mkDerivation {
    pname = "kmod-nvidia-rpm";
    version = nvidia.version;
    dontUnpack = true;
    nativeBuildInputs = [ ];
    buildPhase = ''
      runHook preBuild
      tar -xzf ${fetchurl nvidia.akmods} rpms/kmods/${kmodName}
      runHook postBuild
    '';
    installPhase = "install -Dm644 rpms/kmods/${kmodName} $out";
    dontFixup = true;
  };

  # Modulos .ko.xz Firmados, Extraidos Del RPM De La Capa Akmods NVIDIA.
  modules = stdenvNoCC.mkDerivation {
    pname = "nvidia-open-bazzite";
    version = "${nvidia.version}-${kernel.version}";
    dontUnpack = true;
    nativeBuildInputs = [
      rpm
      cpio
      kmod
      xz
    ];
    installPhase = ''
      runHook preInstall
      rpm2cpio ${kmodRpm} | cpio -idm --quiet
      d=lib/modules/${kernel.modDirVersion}
      # El userspace de abajo debe coincidir exacto con los modulos.
      for m in $(find $d -name 'nvidia*.ko*'); do
        v=$(modinfo -F version $m)
        if [ "$v" != "${nvidia.version}" ]; then
          echo "$m es NVIDIA $v; sources.nix fija ${nvidia.version}" >&2
          exit 1
        fi
      done
      mkdir -p $out/lib/modules
      cp -a $d $out/lib/modules/
      # nixpkgs espera un .cer junto a cada modulo externo; la MOK tiene el real.
      find $out -name '*.ko*' | sed -E 's/\.(xz|zst|gz)$//; s/$/.cer/' | xargs touch
      runHook postInstall
    '';
    dontFixup = true;
    # module.nix deja pasar estos por su chequeo de boot.extraModulePackages.
    passthru.wolverine.vendorSigned = true;
    meta = {
      description = "Modulos NVIDIA open ${nvidia.version} firmados por Universal Blue para ${kernel.modDirVersion}";
      license = with lib.licenses; [
        mit
        gpl2Only
      ];
      platforms = [ "x86_64-linux" ];
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    };
  };

in
# El firmware GSP viene del .run de NVIDIA (nixpkgs solo lo extrae al compilar
# el modulo open, de ahi `firmware = true`). Nada Se Compila Contra El Arbol Del
# Kernel, Que Un Kernel De Vendor No Trae Completo.
((linuxPackages.nvidiaPackages.mkDriver nvidia.userspace).override { firmware = true; })
.overrideAttrs
  (old: {
    passthru = old.passthru // {
      open = modules;
      mod = throw "wolverine: el kernel de Bazzite solo tiene modulos NVIDIA open (hardware.nvidia.open = true).";
    };
  })
