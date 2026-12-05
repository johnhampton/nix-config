final: prev:
let
  inherit (prev.haskell.lib) doJailbreak dontCheck dontHaddock justStaticExecutables;
  inherit (prev.haskell.lib.compose) overrideCabal;
  # WORKAROUND(2026-11-15): Hackage omits Seihou fixtures and its schema submodule.
  # Supply assets from the matching release. See docs/nix-workarounds.md.
  seihouSource = prev.fetchFromGitHub {
    owner = "shinzui";
    repo = "seihou";
    rev = "21a10263c3198e5d724d98f9275d370d80f60d39"; # v0.17.0.0
    hash = "sha256-8GQ1d4nQd8pBfrvle8lU0z3SIIJkfVNRUh7t4CHWa3k=";
  };
  seihouSchema = prev.fetchFromGitHub {
    owner = "shinzui";
    repo = "seihou-schema";
    rev = "82b073b1a737f234f877ae7365fb1045c226477b";
    hash = "sha256-CiNNzh22nU+882HPhHfrxgwcU0tQfBs8YXjn8/uQMcw=";
  };
  # WORKAROUND(2026-11-15): Darwin ps lacks privileged thread state in the sandbox.
  # Match Seihou's release overlay: report unknown state instead of a blank column.
  # Drop with sandbox-compatible upstream process fixtures. See docs/nix-workarounds.md.
  processTools = if prev.stdenv.hostPlatform.isDarwin then
    prev.darwin.ps.overrideAttrs (old: {
      postPatch = (old.postPatch or "") + ''
        substituteInPlace ps/print.c \
          --replace-fail '*cp = mach_state_table[k->state];' "*cp = k->state == 0 ? '?' : mach_state_table[k->state];"
      '';
    })
  else prev.procps;
  hackage = hfinal: name: version: sha256:
    dontHaddock (hfinal.callHackageDirect { pkg = name; ver = version; inherit sha256; } { });
  withProcessTools = overrideCabal (drv: {
    postPatch = (drv.postPatch or "") + ''
      for file in $( ${prev.ripgrep}/bin/rg -l '/bin/(ps|sh)' src test --glob '*.hs'); do
        substituteInPlace "$file" \
          --replace-warn /bin/ps ${processTools}/bin/ps \
          --replace-warn /bin/sh ${prev.runtimeShell}
      done
    '';
  });
  withSeihouAssets = name: overrideCabal (drv: {
    prePatch = (drv.prePatch or "") + ''
      cp -r ${seihouSchema} ../schema
      chmod u+w ../schema
      printf '%s\n' '${seihouSchema.rev}' > ../schema/.seihou-pinned-revision
      cp -r ${seihouSource}/${name}/test/fixtures test/fixtures
    '';
    testToolDepends = (drv.testToolDepends or [ ]) ++ [ prev.git prev.python3 prev.gitleaks ];
  });
  withGitTests = overrideCabal (drv: {
    testToolDepends = (drv.testToolDepends or [ ]) ++ [ prev.git ];
  });
  # Overrides both tools share on GHC 9.12.4.
  common = hfinal: hprev:
    let hackage' = hackage hfinal; in
    {
      streamly = hackage' "streamly" "0.11.1" "sha256-4h1MwaN7eXMvzXKyjggIjjR3BlsGzl4vfCO7VBGGvrc=";
      streamly-core = hackage' "streamly-core" "0.3.1" "sha256-k9h+I74GNsluf55hJFDZiLwEO2x9moFvtCarCeCpaa4=";
      # Revision 1 permits QuickCheck 2.16; apply before cabal2nix and compilation.
      optparse-applicative = dontHaddock (hfinal.callCabal2nix "optparse-applicative"
        (prev.runCommand "optparse-applicative-0.19.0.0-revised" {
          src = prev.fetchzip {
            url = "https://hackage.haskell.org/package/optparse-applicative-0.19.0.0/optparse-applicative-0.19.0.0.tar.gz";
            hash = "sha256-dhqvRILfdbpYPMxC+WpAyO0KUfq2nLopGk1NdSN2SDM=";
          };
          cabalFile = prev.fetchurl {
            url = "https://hackage.haskell.org/package/optparse-applicative-0.19.0.0/revision/1.cabal";
            hash = "sha256-TB3L2/JJj3zdiIJuh2QD23+NgZMZYgYOxMOlehhsbMM=";
          };
        } ''
          cp -r $src $out
          chmod -R u+w $out
          cp $cabalFile $out/optparse-applicative.cabal
        '') { });
      # WORKAROUND(2026-09-10): stale broken marker and missing Python test env.
      # Drop once nixpkgs marks cradle working. See docs/nix-workarounds.md.
      cradle = prev.haskell.lib.markUnbroken (overrideCabal (drv: {
        preCheck = (drv.preCheck or "") + ''
          export PYTHON_BIN_PATH=${prev.python3}/bin/python3
        '';
      }) hprev.cradle);
      generic-lens = hackage' "generic-lens" "2.3.0.0" "sha256-V8M8gkbrrLAsJ42IKa26HnU28sfljwUZuBiCJBV8ABs=";
      generic-lens-core = hackage' "generic-lens-core" "2.3.0.0" "sha256-Abntgf3UMhQed5gOc6sDoVilMc0FRRCh8VJCeoQfNRY=";
      # WORKAROUND(2026-09-10): the suite requires a key and makes live API calls.
      # Drop once upstream provides offline tests. See docs/nix-workarounds.md.
      openai = dontCheck (hackage' "openai" "2.5.4" "sha256-DN++TyDWVP3AU8QGzan+g4eTIioYZGjGLFuvi1Z4mZA=");
    };
  # OKF 0.14 still targets Baikai 0.10.
  okfLayer = hfinal: hprev:
    let hackage' = hackage hfinal; in
    {
      # WORKAROUND(2026-12-05): nixpkgs' claude 1.5.0 bounds http-client-tls <0.4
      # but nixpkgs supplies 0.4.0, and its only suite calls the live API.
      # Only OKF's Baikai 0.10 line still uses it. See docs/nix-workarounds.md.
      claude = dontCheck (doJailbreak hprev.claude);
      okf-cli = withGitTests (hackage' "okf-cli" "0.14.0.0" "sha256-YOZHxutITYApvuEruh7cYUI8C/zFVkeFC45d0IBiEVI=");
      okf-core = hackage' "okf-core" "0.14.0.0" "sha256-xCtWIMuGsa0AcupERzCs5j9JMTnf0JzNKtL9+vLtLKo=";
      baikai = withProcessTools (hackage' "baikai" "0.10.1.1" "sha256-vPieQ7hrbF046FBI9E8Lo0n2i2P/pHk6Qn8Cv/7RQuc=");
      baikai-claude = withProcessTools (hackage' "baikai-claude" "0.7.3.0" "sha256-O82VBJQAy9Jpwp+OgWO54WJ6vRUEPGLuh95ltCsv5r8=");
      baikai-openai = withProcessTools (hackage' "baikai-openai" "0.7.3.1" "sha256-45N4RapXHKL29VeIoTn3KkhU8UHGWjb9keto3Tu6RaM=");
      # WORKAROUND(2026-12-05): Baikai Kit bounds crypton <1.1; nixpkgs has 1.1.5.
      # It only uses Crypto.Hash SHA256. See docs/nix-workarounds.md.
      baikai-kit = withGitTests (doJailbreak (hackage' "baikai-kit" "0.4.0.3" "sha256-xDdV6xGW2vpQrI0NkqlNYrR4QmEM/b75HfySd0ey0l4="));
    };
  # Seihou 0.17 targets Baikai 0.11 and OKF core 0.13.
  seihouLayer = hfinal: hprev:
    let hackage' = hackage hfinal; in
    {
      # WORKAROUND(2026-09-24): Seihou requires effectful-core >=2.7.1.1.
      # WORKAROUND(2026-11-15): Seihou also requires effectful >=2.7.1.0.
      # Drop when nixpkgs supplies these versions. See docs/nix-workarounds.md.
      effectful-core = hackage' "effectful-core" "2.7.1.2" "sha256-OZhGk0UY3BMWF+oUAQnCvF3hnzscBCm0Cz+nz8p2XM8=";
      strict-mutable-base = hackage' "strict-mutable-base" "2.0.0.0" "sha256-3o2PMN8l56X7ULqyNNJrJQZ8xgqqOsxhjm0jfULQt+k=";
      effectful = hackage' "effectful" "2.7.1.0" "sha256-1jr7uWldG/qzNljv41c8ustRFNLnD9DuOFBmL3BYT6g=";
      typesafe-hs = hackage' "typesafe-hs" "0.1.0.0" "sha256-m+MumjyGAFpahfkhmHBBeThOJGmYWoIjtodK17GWiuY=";
      claude-hs = hackage' "claude-hs" "0.1.0.0" "sha256-/yIoQaO2pm3A1f9l3LV5KbpwXeywjkV0lhWZ+IhrLis=";
      okf-core = hackage' "okf-core" "0.13.0.0" "sha256-I9JtbHu8sYk3z74k0uYGNyYaNWvKVtKMVh2roMYfFwU=";
      seihou-cli = withSeihouAssets "seihou-cli" (hackage' "seihou-cli" "0.17.0.0" "sha256-O7torE4jnhW7QMfN+ipnPlj6d/8ePe/pIgBd0Zs+vYg=");
      seihou-core = withSeihouAssets "seihou-core" (hackage' "seihou-core" "0.17.0.0" "sha256-ysaHqu+mv3zxsBDIS7mF+ee1yHBEWmSZ3gedDKWxkTQ=");
      seihou-okf-extension = withGitTests (hackage' "seihou-okf-extension" "0.17.0.0" "sha256-0wbHZHkb3bmFSe+jF2D1/6In8K4H4lCyAPmjW7Rg7R8=");
      baikai = withProcessTools (hackage' "baikai" "0.11.0.0" "sha256-J2kvrOjuF97OIB+Fvj8gjIXHH1/GyiwULmw6QKVJiqc=");
      baikai-claude = withProcessTools (hackage' "baikai-claude" "0.7.3.1" "sha256-FEgfTaIabrjRuLYn5bsn3yRxeKbIknybM52/JRvXn2w=");
      baikai-openai = withProcessTools (hackage' "baikai-openai" "0.7.4.0" "sha256-ZOVv6ryNCPt7NwI2BEZB6coQ8pklg2wU3FV+FA7I/b4=");
      # WORKAROUND(2026-12-05): crypton bound, as in the OKF layer.
      baikai-kit = withGitTests (doJailbreak (hackage' "baikai-kit" "0.4.0.4" "sha256-cVBDOqnJvpWReZ2j8FmLMQxk/mbTHOXMck+ZzCtrpRc="));
      baikai-typesafe = hackage' "baikai-typesafe" "0.1.0.2" "sha256-pJiRA66C40mePU+Wf7dBy/0gc0izRm4KaVByRp8988Q=";
      baikai-effectful = hackage' "baikai-effectful" "0.5.0.1" "sha256-YePLnouIVrUjwUy2XVqJaUTMNaX4Hx0CZhwTMitbceE=";
      shikumi = hackage' "shikumi" "0.5.1.1" "sha256-0S4sFgwyxVahqp+H1Qb/TlSBFvJ9uhjdka5N2EOQJ1g=";
    };
  packageSet = layer: prev.haskell.packages.ghc9124.override {
    overrides = prev.lib.composeExtensions common layer;
  };
  okfPackages = packageSet okfLayer;
  seihouPackages = packageSet seihouLayer;
in
{
  okf = justStaticExecutables okfPackages.okf-cli;
  seihou = prev.symlinkJoin {
    name = "seihou-0.17.0.0";
    paths = [
      # WORKAROUND(2026-09-24): Baikai's Paths modules retain library paths
      # and transitively GHC, although only their versions are used at runtime.
      # Includes the TypeSafe adapter since Seihou 0.16. See docs/nix-workarounds.md.
      (overrideCabal (drv: {
        buildTools = (drv.buildTools or [ ]) ++ [ prev.removeReferencesTo ];
        postFixup = (drv.postFixup or "") + ''
          for dep in ${seihouPackages.baikai} ${seihouPackages.baikai-claude} ${seihouPackages.baikai-openai} ${seihouPackages.baikai-typesafe}; do
            remove-references-to -t "$dep" $out/bin/seihou
          done
        '';
      }) (justStaticExecutables seihouPackages.seihou-cli))
      (justStaticExecutables seihouPackages.seihou-okf-extension)
    ];
  };
}
