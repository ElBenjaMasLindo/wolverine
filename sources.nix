# Artefactos Firmados Y Fijados Por Hash
#
# Todo Lo Que Se Baja Aca Esta Firmado Por Una CA Que Epic Acepta (Universal Blue
# Para El Kernel Y Los Modulos NVIDIA, Microsoft Para El Shim, Fedora Para Grub).
# El Digest De Cada Capa OCI Es Su Sha256: Fijarlo Es Fijar Exactamente Esos Bytes.
#
# Actualizar = Cambiar Estos Hashes Por Los De Una Imagen Nueva (Ver README.md).
# Nada Mas Del Repo Depende De La Version De Kernel O De NVIDIA.

let
  # Capa Unica De Una Imagen Akmods En ghcr.io. El Blob Publico Se Sirve Con
  # Cualquier Token Bearer, Por Eso "QQ==".
  layer = repo: digest: {
    url = "https://ghcr.io/v2/ublue-os/${repo}/blobs/sha256:${digest}";
    curlOptsList = [
      "-H"
      "Authorization: Bearer QQ=="
    ];
    hash = "sha256:${digest}";
  };

in
rec {
  # Kernel Open Gaming Collective De Bazzite, Re-Firmado Por Universal Blue.
  kernel = rec {
    version = "7.2.4";
    release = "ogc3.1.fc44";
    modDirVersion = "${version}-${release}.x86_64";

    # Fuente Vanilla Del Mismo Upstream, Solo Para Herramientas De kernelPackages.
    upstream = {
      url = "https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-${version}.tar.xz";
      hash = "sha256-AXEO4Bc32sSS8brlK+zQV+CNINEViQiaoGrM/0FcKN0=";
    };

    # ghcr.io/ublue-os/akmods:ogc-44-${modDirVersion}
    akmods = layer "akmods" "5d08c9e4e487089a6d6b39ab72c8aea2ab89cad92d5f79ddd69ca11acac3cf99";

    # Certificado MOK De Universal Blue, Extraido Del RPM addons De Esta Misma
    # Capa. Es La CA Que Firma vmlinuz Y Cada modulo NVIDIA open.
    mokRpm = {
      name = "ublue-os-akmods-addons-0.8-1.fc44.noarch.rpm";
    };
  };

  # Modulos NVIDIA Open Firmados Por Universal Blue Para Este Kernel Exacto, Mas
  # El Userspace De NVIDIA A La Misma Version (Los Modulos Rechazan Otra).
  nvidia = rec {
    version = "615.71.09";

    # ghcr.io/ublue-os/akmods-nvidia-open:ogc-44-${kernel.modDirVersion}
    akmods = layer "akmods-nvidia-open" "749086774ad39e877ee04e0664998397b9d498cce27aea6faa89a64620cf57af";
    kmod = version: "kmod-nvidia-${kernel.modDirVersion}-${version}-1.fc44.x86_64.rpm";

    # Argumentos De nixpkgs' mkDriver: Hashes De fetchFromGitHub (Arbol Desempacado).
    userspace = {
      inherit version;
      sha256_64bit = "sha256-zc7tIrvrYSSNGm3qvCWWZz46ZQFpjucayNL9wo87cP4=";
      settingsSha256 = "sha256-LK1LU8mDkM/XVRKPBtuOZh9nIP/lGFLAJnmasEX8jhg=";
      persistencedSha256 = "sha256-qPRb+3d88+2RcpUkoBTbjIaImnQ+jX+/6p1vXcJ5geE=";
    };
  };

  # Cadena De Arranque: Shim Firmado Por Microsoft (Acepta El Firmware Con Las
  # Llaves De MS) Y Grub Firmado Por Fedora (Shim Trae La CA De Fedora Dentro).
  bootChain = {
    shim = {
      url = "https://kojipkgs.fedoraproject.org/packages/shim/16.1/7/x86_64/shim-x64-16.1-7.x86_64.rpm";
      hash = "sha256-ChGfNIjl2ifKVcGGTujhMa+l7PJ2iThboJuAXrAN1gg=";
    };
    grub = {
      url = "https://kojipkgs.fedoraproject.org/packages/grub2/2.12/83.fc45/x86_64/grub2-efi-x64-2.12-83.fc45.x86_64.rpm";
      hash = "sha256-wglogYbUAyN/R5tmaTH4d4z7OwcAqzDdmb9H85YbWuw=";
    };
  };
}
