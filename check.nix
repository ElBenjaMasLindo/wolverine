{
  config,
  lib,
  pkgs,
  ...
}:

let
  expectedRelease = (import ./sources.nix).kernel.modDirVersion;
in
{
  config = lib.mkIf (config.wolverine.enable && config.wolverine.check.enable) {
    environment.systemPackages = [
      (pkgs.writeShellApplication {
        name = "wolverine-check";
        runtimeInputs = [
          pkgs.kmod
          pkgs.sbsigntool
          pkgs.mokutil
          pkgs.gnugrep
          pkgs.coreutils
          pkgs.procps
        ];
        text = ''
          set -uo pipefail
          ok=0; bad=0
          pass() { echo "  ok    - $*"; ok=$((ok+1)); }
          fail() { echo "  FALLA - $*"; bad=$((bad+1)); }
          info() { echo "  info  - $*"; }

          echo "== Kernel corriendo =="
          running="$(uname -r)"
          if [ "$running" = "${expectedRelease}" ]; then
            pass "kernel ${expectedRelease}"
          else
            fail "corres ''${running}, esperabamos ${expectedRelease} (no es el sistema EAC?)"
          fi

          echo "== Firma del kernel =="
          if sbverify --list /run/current-system/kernel 2>/dev/null | grep -q "Universal Blue"; then
            pass "kernel firmado por Universal Blue"
          else
            fail "kernel sin firma de Universal Blue"
          fi

          echo "== Modulos NVIDIA =="
          if ${lib.boolToString config.wolverine.gpu.enable}; then
            if modinfo nvidia >/dev/null 2>&1; then
              if lsmod | grep -q '^nvidia'; then pass "modulo nvidia cargado"; else info "nvidia presente pero no cargado (GPU apagada?)"; fi
            else
              fail "modulo nvidia ausente en el arbol del kernel EAC"
            fi
          else
            info "gpu.enable = false, se omite"
          fi

          echo "== Secure Boot / TPM =="
          if mokutil --sb-state 2>/dev/null | grep -q "SecureBoot enabled"; then pass "Secure Boot activo"; else fail "Secure Boot apagado (BIOS)"; fi
          if mokutil --list-enrolled 2>/dev/null | grep -qi "Universal Blue"; then pass "MOK de Universal Blue enrolada"; else fail "MOK de Universal Blue sin enrolar (bad shim signature al arrancar)"; fi
          if [ -e /dev/tpm0 ]; then pass "TPM presente"; else fail "sin /dev/tpm0"; fi

          echo "== Lockdown / kexec / IOMMU =="
          if [ -f /sys/kernel/security/lockdown ] && grep -q integrity /sys/kernel/security/lockdown; then pass "lockdown integrity"; else fail "lockdown no esta en integrity"; fi
          if [ "$(sysctl -n kernel.kexec_load_disabled 2>/dev/null)" = "1" ]; then pass "kexec deshabilitado"; else fail "kexec habilitado"; fi
          if [ -n "$(ls /sys/kernel/iommu_groups 2>/dev/null)" ]; then pass "IOMMU activo"; else fail "IOMMU inactivo"; fi
          if grep -q "iommu.passthrough=0" /proc/cmdline; then pass "iommu passthrough off"; else fail "falta iommu.passthrough=0"; fi
          if grep -q "bpf" /proc/cmdline; then pass "BPF LSM en cmdline"; else fail "falta bpf en lsm="; fi

          echo
          echo "Resultado: $ok ok, $bad fallas."
          [ "$bad" -eq 0 ]
        '';
      })
    ];
  };
}
