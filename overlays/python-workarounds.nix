_final: prev: {
  # TEMP (2026-12-26): the wheel is named proton-vpn-gtk-app, so nixpkgs'
  # Python metadata check cannot find "proton-vpn" and fails the build.
  # Remove once the pinned nixpkgs contains NixOS/nixpkgs#607213.
  proton-vpn = prev.proton-vpn.overridePythonAttrs (_: {
    dontCheckPythonMetadata = true;
  });

  # TEMP (2026-07-26): pandas-stubs test collection breaks under pytest 9
  # (PytestRemovedIn10Warning escalated to error), failing the whole
  # markitdown -> alpaca chain. Skip its tests until nixpkgs bumps the
  # package; remove this after a flake update builds without it.
  pythonPackagesExtensions =
    prev.pythonPackagesExtensions
    ++ [
      (_pyfinal: pyprev: {
        # pythonImportsCheck imports pandas, which only comes in via the
        # (now skipped) test deps — disable it along with the tests.
        pandas-stubs = pyprev.pandas-stubs.overridePythonAttrs (_: {
          doCheck = false;
          pythonImportsCheck = [];
        });
        # TEMP (2026-11-01): wandb 0.31.0 on python3.14 has one flaky
        # signal/exit-code test that fails in the sandbox, breaking the
        # spacy -> kokoro -> alpaca chain. Remove after a flake update.
        wandb = pyprev.wandb.overridePythonAttrs (old: {
          disabledTests =
            (old.disabledTests or [])
            ++ ["test_agent_process_poll_reports_function_system_exit"];
        });
        # TEMP (2026-12-26): newer mcp adds an "issuer" field that fastmcp
        # 3.4.7's exact-match snapshot test does not expect, breaking
        # mcp-nixos (NixOS/nixpkgs#607352). Remove once that is closed.
        fastmcp = pyprev.fastmcp.overridePythonAttrs (old: {
          disabledTests =
            (old.disabledTests or [])
            ++ ["test_storage_data_structure"];
        });
      })
    ];
}
