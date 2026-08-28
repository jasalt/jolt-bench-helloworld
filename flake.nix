{
  description = "Reproducible Jolt versus Chez Scheme hello-world benchmark";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    jolt.url = "git+https://github.com/jolt-lang/jolt?rev=8fcba79f8b33628af926f88032d93a1b31c24235&submodules=1";
  };

  outputs = { self, nixpkgs, jolt }:
    let
      systems = [ "x86_64-linux" ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
    in {
      devShells = forAllSystems (system:
        let pkgs = nixpkgs.legacyPackages.${system};
        in {
          default = pkgs.mkShell {
            packages = [
              jolt.packages.${system}.jolt
              pkgs.chez
              pkgs.python3
              pkgs.gawk
              pkgs.coreutils
              pkgs.gnumake
              pkgs.stdenv.cc
              pkgs.lz4
              pkgs.zlib
            ] ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.libuuid ];

            JOLT = "${jolt.packages.${system}.jolt}/bin/jolt";
            CHEZ = "${pkgs.chez}/bin/scheme";
            PETITE = "${pkgs.chez}/bin/petite";
          };
        });
    };
}
