# Modulo NixOS: Un `specialisation.eac` Que Arranca En El Kernel Firmado De
# Bazzite Con Los Requisitos De EAC Linux v2 Aplicados. El Sistema Normal Queda
# Intacto; `nh os switch` Reconstruye Ambos Sin Romper Nada.
#
# En nixos-config:
#   inputs.wolverine.url = "path:/ruta/a/wolverine";
#   modules = [ inputs.wolverine.nixosModules.default ];   # o nixosModules.<pc>
#   wolverine.enable = true;
{
  lib,
  kernelFor,
}:

{ config, pkgs, ... }:

let
  cfg = config.wolverine;

  iommuParams = {
    auto = [
      "intel_iommu=on"
      "amd_iommu=on"
    ];
    intel = [ "intel_iommu=on" ];
    amd = [ "amd_iommu=on" ];
    off = [ ];
  }.${cfg.iommu};

  # Requisitos De EAC Aplicados Al Sistema EAC (Specialisation), Con El Kernel
  # Firmado Del Vendor En Lugar Del De nixpkgs.
  eacConfig =
    { config, pkgs, ... }:
    let
      k = kernelFor pkgs;
      kernel = k.linuxPackages.kernel;
    in
    {
      # Kernel Y Modulos Firmados Con Llaves Conocidas.
      boot.kernelPackages = lib.mkForce k.linuxPackages;

      # Lockdown Integridad, IOMMU Con Passthrough Apagado. BPF LSM Ya Viene Del
      # security.lsm De NixOS (Que Agrega `bpf` Al cmdline).
      # iommu.auto Pone intel_iommu Y amd_iommu: el kernel usa el que corresponde.
      boot.kernelParams = [
        "lockdown=integrity"
        "iommu.passthrough=0"
        # EAC Exige Este Sysctl En El Cmdline (Al Arrancar), No Solo En Runtime.
        "sysctl.kernel.kexec_load_disabled=1"
      ] ++ iommuParams;
      # mkDefault Porque El Host Puede Definirlo (p.ej. modules/security/kernel.nix)
      # Y La Opcion Es Unica: Sin Prioridad, Choca Al Evaluar La Specialisation.
      boot.kernel.sysctl."kernel.kexec_load_disabled" = lib.mkDefault 1;

      # -- NVIDIA --
      # Aceptar La Licencia Solo En Esta Rama: El Sistema Normal No La Hereda.
      nixpkgs.config = lib.mkIf cfg.gpu.enable {
        allowUnfree = true;
        nvidia.acceptLicense = true;
      };
      hardware.nvidia = lib.mkIf cfg.gpu.enable {
        package = lib.mkForce k.nvidia;
        open = true;
        modesetting.enable = true;
      };

      # Modulos Externos Compilados Rompen Contra El Kernel De Vendor (Sin `dev`).
      # Virtualbox Se Apaga Solo En Esta Rama: NixOS No Lo Evalua Al Desactivarlo.
      virtualisation.virtualbox.host.enable = lib.mkForce false;

      # Modulos Del Default De initrd Que Este Kernel No Trae (p.ej. pcips2).
      boot.initrd.allowMissingModules = true;

      # El Setup De EAC Linux v2 (Que Fortnite Lanza Desde El Contenedor Proton Via
      # pkexec) Escribe /usr/local/bin/easyanticheat_eos Y Sus Unidades En
      # /usr/lib/systemd/system; En NixOS Esos Dir No Existen Y Falla Con 127.
      # nix-ld Da libsystemd.so.0 Al Binario De Epic (Que No Es De Nix).
      systemd.tmpfiles.rules = [
        "d /usr/lib/systemd/system 0755 root root -"
        "d /usr/local/bin 0755 root root -"
      ];
      programs.nix-ld.enable = true;

      # El Instalador (shim, grub, kernel firmado, initrd Con Sus Modulos) Se Arma
      # Con El Kernel De Esta Rama. Lo Corre switch-to-configuration En Cada
      # Rebuild (ver cfg.boot.mode).
      system.build.wolverineEntry = pkgs.callPackage ./boot-chain.nix {
        src = (import ./sources.nix).bootChain;
        kernelImage = "${kernel}/bzImage";
        # initialRamdisk Es Un Directorio (initrd.zst -> initrd); El Archivo Es El De Adentro.
        initrd = "${config.system.build.initialRamdisk}/initrd";
        inherit (cfg) label;
        mode = cfg.boot.mode;
        kernelParams = config.boot.kernelParams;
      };

      # Si Se Cambia Con `nh Os switch -s Eac`, El Toplevel Activado Es Este Y
      # El Del Base No Corre; El Eac Instala Lo Suyo Propio (Mismo Contenido).
      # En modo efi-entry La Instalacion Se Hace Por activationScripts (abajo), No
      # Dependemos De Que systemd-boot Este Activado.
      boot.loader.systemd-boot.extraInstallCommands = lib.mkIf (cfg.install && cfg.boot.mode == "replace-systemd-boot") (
        lib.mkAfter ''
          ${config.system.build.wolverineEntry}/bin/wolverine-install "$1" "${config.boot.loader.efi.efiSysMountPoint}"
        ''
      );

      # En efi-entry La Instalacion Va Por Activation (No Depende De systemd-boot).
      system.activationScripts.wolverine-install = lib.mkIf (cfg.install && cfg.boot.mode == "efi-entry") ''
        ${config.system.build.wolverineEntry}/bin/wolverine-install "$systemConfig" "${config.boot.loader.efi.efiSysMountPoint}"
      '';
    };

in
{
  imports = [ ./check.nix ];

  options.wolverine = {
    enable = lib.mkEnableOption "un objetivo de arranque compliant con EAC Linux v2 sobre un kernel firmado";

    check.enable = lib.mkEnableOption "el comando `wolverine-check` (diagnostico de la cadena)" // {
      default = true;
    };

    gpu.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        En La Ruta EAC, Usar Los Modulos NVIDIA Open Firmados Por Universal Blue Y
        El Userspace De La Misma Version. Requiere GPU Turing (GTX 16xx, RTX 20xx)
        O Mas Nueva. Poner En false Para AMD/Intel.
      '';
    };

    iommu = lib.mkOption {
      type = lib.types.enum [
        "auto"
        "intel"
        "amd"
        "off"
      ];
      default = "auto";
      description = ''
        Parametros De IOMMU En El Cmdline De La Rama EAC. auto Agrega intel_iommu
        Y amd_iommu (el kernel ignora el que no corresponde); intel/amd Fijan Uno;
        off No Agrega Ninguno (EAC Exige IOMMU, Solo Si Ya Lo Traes Por Otro Lado).
      '';
    };

    boot.mode = lib.mkOption {
      type = lib.types.enum [
        "replace-systemd-boot"
        "efi-entry"
      ];
      default = "replace-systemd-boot";
      description = ''
        Como Se Instala La Cadena (shim, grub, kernel, initrd, grub.cfg):
        - replace-systemd-boot: Pisa <ESP>/EFI/systemd/systemd-bootx64.efi (el archivo
          que el firmware ya carga). Cero NVRAM; para firmware que no deja crear
          entries (p.ej. Lenovo Legion).
        - efi-entry: Archivos En <ESP>/EFI/wolverine/ + Un Entry De Firmware Via
          efibootmgr (necesita canTouchEfiVariables). No Toca systemd-boot.
      '';
    };

    install = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Escribir La Cadena De Arranque En La ESP En Cada Rebuild. Ver boot.mode.
      '';
    };

    label = lib.mkOption {
      type = lib.types.str;
      default = "NixOS EAC";
      description = "Etiqueta Del Menuentry De Grub (Y Del Entry De Firmware En efi-entry).";
    };
  };

  config = lib.mkIf cfg.enable {
    specialisation.eac.configuration = eacConfig;

    # Lo Instala El Sistema Base En Cada Rebuild (El Que Corre switch-to-configuration
    # Sin --specialisation). `? eac` Porque En La Rama Eac `specialisation` No
    # Tiene Hijos (Hijos Anidados Ignorados); Alla Lo Instala eacConfig Arriba.
    # Solo Aplica En replace-systemd-boot; En efi-entry Lo Hace activationScripts.
    boot.loader.systemd-boot.extraInstallCommands =
      lib.mkIf (cfg.install && cfg.boot.mode == "replace-systemd-boot" && config.specialisation ? eac)
        (
          lib.mkAfter ''
            ${config.specialisation.eac.configuration.system.build.wolverineEntry}/bin/wolverine-install "$1" "${config.boot.loader.efi.efiSysMountPoint}"
          ''
        );

    # En efi-entry No Dependemos De systemd-boot: En Cada Activacion Reinstalamos
    # La Cadena Con El Toplevel Actual (El Base Usa La Entry De La Specialisation;
    # La Rama Eac Tiene Su Propia en eacConfig). Es Idempotente (efibootmgr Solo
    # Crea El Entry Si No Existe).
    system.activationScripts.wolverine-install =
      lib.mkIf (cfg.install && cfg.boot.mode == "efi-entry" && config.specialisation ? eac)
        ''
          ${config.specialisation.eac.configuration.system.build.wolverineEntry}/bin/wolverine-install "$systemConfig" "${config.boot.loader.efi.efiSysMountPoint}"
        '';

    # La CA De Universal Blue (Que Firma El Kernel Y Los Modulos NVIDIA) Tiene Que
    # Estar Enrolada En La NVRAM Para Que shim Acepte Nuestro Kernel. Se Encola
    # Una Sola Vez (mokutil --import); MokManager Lo Confirma En El Proximo
    # Arranque, Antes De Poder Usar La Ruta EAC. Archivo Versionado En El Repo.
    # El Import Va Con Password Hash Fijo: Sin El, mokutil Lo Pide Interactivo Y
    # En Un activationScript (Sin TTY) Fallaria. Se Mira `--list-enrolled` (Texto)
    # Porque El Exit De `--test-key` Cambia Entre Versiones De mokutil.
    system.activationScripts.wolverine-mok = lib.mkIf cfg.enable ''
      mok=${pkgs.mokutil}/bin/mokutil
      if ! $mok --list-enrolled 2>/dev/null | ${pkgs.gnugrep}/bin/grep -qi "Universal Blue"; then
        hash=$($mok --generate-hash=eac)
        printf '%s' "$hash" > /tmp/wolverine-mok-pw
        $mok -f /tmp/wolverine-mok-pw -i ${./ublue-kernel-mok.der} >/dev/null 2>&1 || true
        rm -f /tmp/wolverine-mok-pw
      fi
    '';

    # Si Se Corre `nh os switch/test/boot` Desde El Kernel Firmado (ogc), Se
    # Agrega Solo `-s eac` Para Quedar En La Specialisation Sin Reiniciar.
    # Desde El Sistema Normal Queda Tal Cual (nh Os switch = Base).
    programs.fish.interactiveShellInit = lib.mkAfter ''
      function nh
          set -l a $argv[1..2]
          if string match -q "*-ogc*" (uname -r); and test "$a[1]" = os; and contains -- $a[2] switch test boot
              command nh $argv[1..2] -s eac $argv[3..]
          else
              command nh $argv
          end
      end
    '';
  };
}
