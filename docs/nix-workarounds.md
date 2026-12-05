# Nix Workarounds

Temporary patches and overrides added to work around **upstream** breakage
(nixpkgs, nix-darwin, home-manager, flake inputs). Each entry is a candidate for
removal once upstream ships a fix.

**Check this file during every `nix-flake-upgrade`.** After the lock file is
updated but before merging, attempt to remove each workaround below and rebuild.
If the build still succeeds, upstream has fixed the issue — delete the workaround
in the same upgrade.

## How to add an entry

When you add a workaround, also:

1. Leave a `WORKAROUND(YYYY-MM-DD):` comment at the code site explaining the
   root cause and pointing back to this file.
2. Add a row here with enough detail to test removal later.

Keep the code comment and this file in sync; when you remove the workaround,
remove both.

## Active workarounds

### claude: http-client-tls bound and live test suite

- **Added:** 2026-12-05 (replaces the 2026-09-24 Hackage claude 1.5.0 pin)
- **Root cause:** nixpkgs now supplies claude 1.5.0, which OKF's baikai-claude 0.7.3.0 needs, but it bounds http-client-tls <0.4 while nixpkgs supplies 0.4.0. Its only test suite reads ANTHROPIC_KEY and calls the live API. Seihou's baikai-claude 0.7.3.1 uses claude-hs instead.
- **Workaround:** Jailbreak nixpkgs' claude and disable its tests in the OKF package set.
- **Files:** overlays/shinzui-tools.nix, wired in flake.nix.
- **Remove when:** OKF moves to baikai-claude 0.7.3.1 or later (claude-hs), or claude ships a release allowing http-client-tls 0.4. Remove the `claude` override, then run `nix build .#legacyPackages.aarch64-darwin.okf` followed by `just build`.

### baikai-kit: crypton bound excludes nixpkgs' crypton

- **Added:** 2026-12-05
- **Root cause:** baikai-kit 0.4.0.3 and 0.4.0.4 bound crypton >=1.0 && <1.1; nixpkgs supplies 1.1.5. Baikai Kit only uses Crypto.Hash SHA256, which is unchanged.
- **Workaround:** Jailbreak baikai-kit in both the OKF and Seihou package sets; its tests still run.
- **Files:** overlays/shinzui-tools.nix, wired in flake.nix.
- **Remove when:** A baikai-kit release allows crypton 1.1. Remove both `doJailbreak` wrappers on baikai-kit, then build both tools followed by `just build`.

### effectful-core: nixpkgs version too old for Seihou

- **Added:** 2026-09-24
- **Root cause:** seihou-core 0.17.0.0 needs effectful-core >=2.7.1.1; the locked nixpkgs supplies 2.6.1.0. effectful-core 2.7 in turn needs strict-mutable-base >=2.0, and nixpkgs supplies 1.1.0.0.
- **Workaround:** Pin Hackage effectful-core 2.7.1.2, strict-mutable-base 2.0.0.0, and effectful 2.7.1.0 in the Seihou package set. Seihou 0.16.0.0 and later also require effectful >=2.7.1.0; extended on 2026-11-15.
- **Files:** overlays/shinzui-tools.nix, wired in flake.nix.
- **Remove when:** nixpkgs supplies effectful-core >=2.7.1.1 and effectful >=2.7.1.0. Remove the effectful, effectful-core, and strict-mutable-base overrides, then run `nix build .#legacyPackages.aarch64-darwin.seihou` followed by `just build`.

### cradle: stale broken marker

- **Added:** 2026-09-10
- **Root cause:** nixpkgs marks cradle 0.0.0.0 broken from a 2024 Hydra failure and refuses evaluation of the Baikai dependency. Its test harness also requires PYTHON_BIN_PATH, which the stock derivation does not set.
- **Workaround:** Clear that package's marker only inside the tools' GHC 9.12.4 sets; set PYTHON_BIN_PATH to the Nix Python interpreter and retain its tests to validate compatibility.
- **Files:** overlays/shinzui-tools.nix, wired in flake.nix.
- **Remove when:** nixpkgs no longer marks cradle broken and supplies the required test environment. Remove the cradle override and build both tools followed by `just build`.

### openai: live API test suite

- **Added:** 2026-09-10
- **Root cause:** openai 2.5.4's only test suite reads OPENAI_KEY and performs live API operations, including paid generation and remote resource creation; it cannot run in a reproducible Nix sandbox. The actual build failed on the missing key after successful compilation.
- **Workaround:** Disable only openai's tests in the overrides both tools share; retain adapter and application tests.
- **Files:** overlays/shinzui-tools.nix, wired in flake.nix.
- **Remove when:** An upstream release separates offline tests from live integration tests. Enable the offline suite and build both tools followed by `just build`.

### Seihou: Hackage archives omit test fixtures and schema

- **Added:** 2026-11-15
- **Root cause:** Seihou core and CLI 0.16.0.0 and 0.17.0.0 omit test/fixtures and the schema submodule from their Hackage archives. Their tests import those files from the package and its parent directory.
- **Workaround:** Supply test fixtures from the exact release Git commit (v0.17.0.0 since 2026-12-05) and schema from its recorded submodule revision; include Git, Python, and Gitleaks for integration tests. This replaces the older disabled core suite and fixture exclusions.
- **Files:** overlays/shinzui-tools.nix, wired in flake.nix.
- **Remove when:** Both Hackage archives contain their fixtures and provide the schema at the paths the tests use. Remove `withSeihouAssets`, `seihouSource`, and `seihouSchema`, then build both tools followed by `just build`.

### Baikai: hardcoded process tools in the Darwin sandbox

- **Added:** 2026-11-15
- **Root cause:** Baikai 0.10.1.1 and 0.11.0.0 and their adapters use /bin/ps and /bin/sh in runtime process handling and test fixtures. System ps cannot inspect processes in the Nix Darwin sandbox; packaged Darwin ps emits a blank state when privileged thread state is unavailable.
- **Workaround:** Use Nix's shell and packaged ps, applying Seihou's release ps patch (unchanged through v0.17.0.0) to emit an unknown state. Apply the paths to the runtime handler and test fixtures. This replaces process-related test exclusions.
- **Files:** overlays/shinzui-tools.nix, wired in flake.nix.
- **Remove when:** Baikai and adapters use declared process tools and sandbox-compatible fixtures. Remove `withProcessTools` and `processTools`, build both tools with their tests, then run `just build`.

### Baikai: Paths modules leak GHC into Seihou

- **Added:** 2026-09-24
- **Root cause:** Baikai 0.11.0.0, Baikai Claude 0.7.3.1, Baikai OpenAI 0.7.4.0, and Baikai TypeSafe 0.1.0.2 import their generated Paths modules for version strings. Those modules retain library installation paths, which transitively reference GHC. Seihou passes its CLI tests but fails justStaticExecutables' disallowGhcReference check without this fix.
- **Workaround:** Remove references to those four library paths from bin/seihou after fixup. Only their version values are used at runtime; the installation directories are unused. Extended to the TypeSafe adapter on 2026-11-15.
- **Files:** overlays/shinzui-tools.nix, wired in flake.nix.
- **Remove when:** Baikai packages no longer retain these Paths directories, or nixpkgs strips them. Remove the overrideCabal wrapper around seihou-cli, then build Seihou followed by `just build`.

### haskell-debug-adapter: incompatible with hie-bios 0.20+

- **Added:** 2026-12-05
- **Root cause:** haskell-debug-adapter 0.0.42.0 (latest on Hackage) passes a FilePath to `HIE.getCompilerOptions`, which takes a `TargetWithContext` since hie-bios 0.20. The locked nixpkgs supplies hie-bios 0.21.0, and the package's `hie-bios >=0.13` bound does not exclude it.
- **Workaround:** Build haskell-debug-adapter against Hackage hie-bios 0.19.0 (its tests disabled; they drive real cabal/stack projects). haskell-debug-adapter's own tests still run.
- **Files:** overlays/haskell-debug-adapter-fix.nix, wired in flake.nix; used by home/nixvim/haskell-tools-nvim.nix.
- **Remove when:** A haskell-debug-adapter release supports hie-bios >=0.20, or nixpkgs patches it. Remove the overlay and its flake.nix line, then run `just build`.
