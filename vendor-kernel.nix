# Kernel Firmado De Bazzite (Open Gaming Collective, Re-Firmado Por Universal Blue)
# Reempacado Como Un boot.kernelPackages.
#
# Cada Byte De vmlinuz Y De Cada .ko Queda Como Lo Entrego Universal Blue: vmlinuz
# Va Firmado Authenticode Contra La CA UBlue Y Cada Modulo Lleva Una Firma PKCS#7
# De La Llave De Ese vmlinuz. Por Eso dontFixup Y Ningun Parche.
#
# La Cadena De NixOS Espera Un Kernel Con `features` Y `config` (Para Saltarse
# system.requiredKernelConfig Y Otras Comprobaciones). Se Los Damls Desde El
# Config Vendorizado, Que Es Lo Minimo Para Que NixOS Evalue Sin IFD.
{
  lib,
  stdenv,
  stdenvNoCC,
  fetchurl,
  runCommand,
  kmod,
  rpm,
  cpio,
  sources,
  kernelPatches ? [ ],
  randstructSeed ? "",
  features ? { },
}:

assert lib.assertMsg (
  kernelPatches == [ ]
) "wolverine: no se pueden aplicar kernelPatches al kernel firmado de Bazzite.";
assert lib.assertMsg (
  randstructSeed == ""
) "wolverine: no se puede cambiar randstructSeed del kernel firmado de Bazzite.";

let
  inherit (sources.kernel) version modDirVersion upstream;
  akmodsTar = fetchurl sources.kernel.akmods;
  rpms = [
    "kernel-core"
    "kernel-modules"
  ];

  # Desempaqueta Los RPM Del Kernel De Una Capa Akmods A Un Layout Unico.
  unpacked = stdenvNoCC.mkDerivation {
    pname = "bazzite-kernel-unpacked";
    inherit version;
    src = akmodsTar;
    sourceRoot = ".";
    unpackCmd = "tar -xzf $curSrc";
    nativeBuildInputs = [
      rpm
      cpio
    ];
    installPhase = ''
      runHook preInstall
      mkdir $out
      for r in ${builtins.concatStringsSep " " rpms}; do
        rpm2cpio kernel-rpms/$r-${modDirVersion}.rpm | cpio -idm --quiet
      done
      m=lib/modules/${modDirVersion}
      mv $m/vmlinuz $out/vmlinuz
      cp $m/config $out/config
      # Basura De Instalacion Del Vendor, Igual Que En Fedora.
      rm -rf $m/{.vmlinuz.hmac,build,source,updates,weak-updates,systemtap}
      mv $m $out/modules
      runHook postInstall
    '';
    dontFixup = true;
  };

  # Lista Vendored: Todo Nombre Que modprobe Resuelve (Modulos Y Aliases), Con -
  # Normalizado A _. El Kernel Falla Al Construir Si La Derivacion Se Desvia.
  # Se Genera En Modo Build (IFD), Por Eso Nix Lo Hace Antes De Evaluar El Kernel.
  vendored = runCommand "bazzite-kernel-vendored-${version}" { nativeBuildInputs = [ kmod ]; } ''
    mkdir $out
    cp ${unpacked}/config $out/kernel-config
    cp -r ${unpacked}/modules tree && chmod -R u+w tree
    mkdir -p root/lib/modules && mv tree root/lib/modules/${modDirVersion}
    depmod -b root ${modDirVersion}
    m=root/lib/modules/${modDirVersion}
    {
      find $m -name '*.ko*' -printf '%f\n' | sed -E 's/\.ko(\.xz|\.zst|\.gz)?$//'
      sed -E 's|.*/||; s/\.ko$//' $m/modules.builtin
      tr '\0' '\n' < $m/modules.builtin.modinfo 2>/dev/null | sed -nE 's/^[^.]+\.alias=//p' || true
    } | grep -E '^[A-Za-z0-9_-]+$' | tr - _ | LC_ALL=C sort -u > $out/kernel-modules.list
  '';

  config =
    let
      matchLine =
        line:
        let
          m = builtins.match "(CONFIG_[^=]+)=([ym])" line;
        in
        lib.optional (m != null) {
          name = builtins.elemAt m 0;
          value = builtins.elemAt m 1;
        };
      values = lib.listToAttrs (
        lib.concatMap matchLine (lib.splitString "\n" (builtins.readFile "${vendored}/kernel-config"))
      );
      attrName = attr: "CONFIG_" + attr;
    in
    rec {
      isSet = attr: values ? ${attrName attr};
      getValue = attr: values.${attrName attr} or null;
      isYes = attr: getValue attr == "y";
      isNo = attr: getValue attr == "n";
      isModule = attr: getValue attr == "m";
      isEnabled = attr: isModule attr || isYes attr;
      isDisabled = attr: !(isSet attr) || isNo attr;
    }
    // values;

in
stdenvNoCC.mkDerivation {
  pname = "linux-bazzite";
  inherit version;

  dontUnpack = true;
  nativeBuildInputs = [ kmod ];

  installPhase = ''
    runHook preInstall
    install -Dm444 ${unpacked}/vmlinuz $out/bzImage
    mkdir -p $out/lib/modules
    dst=$out/lib/modules/${modDirVersion}
    cp -a ${unpacked}/modules $dst
    chmod -R u+w $out/lib/modules
    depmod -b $out ${modDirVersion}
    # nixpkgs espera un .cer por modulo fuera de modules.order; las llaves del
    # vendor ya estan dentro de su vmlinuz, asi que estos quedan vacios.
    cd $dst
    touch modules.cer
    comm -13 <(LC_ALL=C sort modules.order) \
      <(find . -name '*.ko*' -printf '%P\n' | sed -E 's/\.(xz|zst|gz)$//' | LC_ALL=C sort) \
      | sed 's/$/.cer/' | xargs -r touch
    cd - >/dev/null
    runHook postInstall
  '';

  dontFixup = true;

  passthru = {
    inherit version modDirVersion config;
    configfile = "${vendored}/kernel-config";
    unpacked = unpacked;
    vendored = vendored;
    # Nombres Que modprobe Resuelve En Este Kernel, - Normalizado A _.
    moduleNames = lib.filter (n: n != "") (lib.splitString "\n" (builtins.readFile "${vendored}/kernel-modules.list"));
    # Para Herramientas De kernelPackages (turbostat, cpupower): Construidas
    # Desde La Fuente Vanilla Con `stdenv`. La Fuente Fedora No Importa.
    src = fetchurl upstream;
    patches = [ ];
    inherit stdenv;
    target = "bzImage";
    isModular = true;
    buildDTBs = false;
    kernelOlder = lib.versionOlder version;
    kernelAtLeast = lib.versionAtLeast version;
    # Definir `features` Hace Que NixOS Se Salte system.requiredKernelConfig.
    features = {
      ia32Emulation = config.isYes "IA32_EMULATION";
      efiBootStub = config.isYes "EFI_STUB";
    };
    wolverine = {
      vendor = "bazzite";
      release = "fc44";
    };
  };

  meta = {
    description = "Kernel y modulos firmados de Bazzite (${modDirVersion})";
    license = lib.licenses.gpl2Only;
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
