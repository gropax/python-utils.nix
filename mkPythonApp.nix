{ nixpkgs, flake-utils, uv2nix, pyproject-nix, pyproject-build-systems, ... }:

pythonGetter: projectName: projectDir: binaries:

  flake-utils.lib.eachDefaultSystem (system:
    let 
      pkgs = import nixpkgs { inherit system; };
      python = pythonGetter pkgs;

      workspace = uv2nix.lib.workspace.loadWorkspace {
        workspaceRoot = projectDir;
      };

      uvLockedOverlay = workspace.mkPyprojectOverlay {
        sourcePreference = "wheel";  # Or "sdist" ??
      };

      pythonSet =
        (pkgs.callPackage pyproject-nix.build.packages { inherit python; })
        .overrideScope (nixpkgs.lib.composeManyExtensions [
          pyproject-build-systems.overlays.default  # Build tools
          uvLockedOverlay  # Locked dependencies
        ]);

      projectPkg = pythonSet.${projectName};
      defaultBinary = builtins.head binaries;

      pythonEnvName = projectName + "-env";
      pythonEnv = pythonSet.mkVirtualEnv pythonEnvName workspace.deps.default;

      inherit (pkgs.callPackages pyproject-nix.build.util { }) mkApplication;

      pkg = mkApplication {
        venv = pythonEnv;
        package = projectPkg;
      };

      apps = builtins.listToAttrs (map
        (bin: {
          name = bin;
          value = {
            type = "app";
            program = "${pkg}/bin/${bin}";
          };
        })
        binaries
      );

      defaultApp = apps.${defaultBinary};

    in {
      devShells.default = pkgs.mkShell {
        name = projectName;
        packages = [
          pythonEnv
          python  # FIXME: Needed to add this for uv to find python in shell
          pkgs.ruff
          pkgs.uv
        ];

        shellHook = ''
          uv sync
        '';

        # Needed for Jupyter Lab
        LD_LIBRARY_PATH = pkgs.lib.makeLibraryPath [
          pkgs.stdenv.cc.cc.lib
          pkgs.zeromq
        ];

        # Fix for opening tmux in nix-shell env
        SHELL = "${pkgs.bashInteractive}/bin/bash";
      };

      packages.${projectPkg.pname} = pkg;
      packages.default = pkg;

      apps = apps // {
        default = defaultApp;
      };
    }
  )
