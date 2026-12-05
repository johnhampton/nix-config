{ inputs, ... }:
# WORKAROUND(2026-12-05): haskell-debug-adapter 0.0.42.0 passes a FilePath to
# HIE.getCompilerOptions, which takes a TargetWithContext since hie-bios 0.20.
# nixpkgs now supplies hie-bios 0.21.0. Build it against hie-bios 0.19.0.
# See docs/nix-workarounds.md.
final: prev: {
  haskellPackages = prev.haskellPackages.override (old: {
    overrides = prev.lib.composeExtensions (old.overrides or (_: _: { })) (hfinal: hprev: {
      haskell-debug-adapter = hprev.haskell-debug-adapter.override {
        hie-bios = prev.haskell.lib.dontCheck (hfinal.callHackageDirect {
          pkg = "hie-bios";
          ver = "0.19.0";
          sha256 = "sha256-d+8MJ4Q0NCz529PntmN/4l9j1DNKvdMOPPwoKUszOmU=";
        } { });
      };
    });
  });
}
