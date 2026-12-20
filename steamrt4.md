# steamrt4 y el fallo de Fortnite tras reinstalar

## Que Pasa

Fortnite via Heroic falla al lanzar con:

```text
CRITICAL: steamrt4 validation failed
CRITICAL: Could not find steamrt4_platform_* in '/home/elbenjamaslindo/.local/share/umu/steamrt4'
ERROR: Digest mismatched: SteamLinuxRuntime_4.tar.xz
```

`umu-launcher` 1.4.0 descarga `steamrt4` en runtime, por usuario, a
`~/.local/share/umu/steamrt4`. No viene de Nix ni del flake, por eso puede
aparecer recien al reinstalar aunque `flake.lock` no cambie: antes el runtime
ya existia en el disco viejo y no hacia falta descargarlo.

El error puntual es del CDN de Steam: `latest-public-beta` sirve metadatos
desincronizados. El `SHA256SUMS` corresponde al build `4.0.20261110.268882`
(`44ac...`) y el tarball servido es el build nuevo `4.0.20261209.273066`
(`137c...`). `umu` compara contra el hash del manifiesto viejo y aborta.

## Workaround Temporal

El build fijo `4.0.20261209.273066` es consistente y su SHA256 es
`137c4bbb3527de425518e404b9b188c88f07886fecc29504134f29e7f28ee0ef`.

El script ya verificado descarga/extrae ese build para `elbenjamaslindo` y deja
la marca `.installed.ok` y el symlink `umu` que espera `umu-launcher`:

```bash
sudo bash /tmp/opencode/fix-umu-runtime.sh
```

`~/.local/share/umu` esta preservado, asi que el arreglo sobrevive reinicios.
No va en el modulo de wolverine: es estado de usuario descargado por Heroic/umu,
no configuracion declarativa, y el problema de sincronizacion es upstream.
