# Preset Para Esta Legion 5 15ITH6H (82JH, BIOS INSYDE)
# NVIDIA RTX 3060 Mobile (Ampere, NVIDIA Open) + Firmware Que No Deja Crear
# Entries EFI: La Cadena Reemplaza <ESP>/EFI/systemd/systemd-bootx64.efi.
{ ... }:

{
  wolverine.enable = true;
  wolverine.gpu.enable = true;
  wolverine.iommu = "intel";
  wolverine.boot.mode = "replace-systemd-boot";
}
