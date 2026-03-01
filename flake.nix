{
  inputs = {
    nixpkgs.url = "nixpkgs";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = {
    nixpkgs,
    flake-utils,
    ...
  }:
    flake-utils.lib.eachDefaultSystem (system: let
      pkgs = import nixpkgs {inherit system;};

      inherit (pkgs) mkShell;

      python = pkgs.python3.withPackages (pypkgs:
        (with pypkgs; [
          watchfiles
          click
          jinja2
        ])
        ++ [
          (
            pypkgs.buildPythonPackage rec {
              pname = "duct";
              version = "1.0.1";

              pyproject = true;

              src = pypkgs.fetchPypi {
                inherit pname version;
                sha256 = "sha256-pGg5NV+CWF5k80isZAHx7CGrGcGG5mHRYdTpzrOiQNc=";
              };

              buildInputs = with pypkgs; [
                hatchling
              ];
            }
          )
        ]);

      shell = mkShell {
        name = "elm-demo-shell";

        buildInputs =
          (with pkgs.elmPackages; [
            elm
            elm-language-server
          ])
          ++ (with pkgs; [
            tailwindcss_4
            tailwindcss-language-server
            uglify-js
            caddy
          ])
          ++ [
            python
          ];
      };
    in {
      devShells.default = shell;
    });
}
