{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-25.05";
    nixpkgs-new.url = "github:nixos/nixpkgs/nixos-26.05";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs =
    {
      self,
      nixpkgs,
      nixpkgs-new,
      flake-utils,
    }:

    {
      pxeServer =
        { nfsServer }:

        let
          system = "x86_64-linux";

          pkgs = import nixpkgs {
            inherit system;
            config = {
              allowUnfree = true;
            };
          };

          newPkgs = import nixpkgs-new {
            inherit system;
            config = {
              allowUnfree = true;
            };
          };

          sys = nixpkgs.lib.nixosSystem {
            inherit system;
            modules = [
              ((import ./configuration.nix) { inherit newPkgs; })
              { netboot.nfsServer = nfsServer; }
            ];
          };

          sysMin = nixpkgs-new.lib.nixosSystem {
            inherit system;
            modules = [
              ((import ./configuration-min.nix) { inherit newPkgs; })
              { netboot.nfsServer = nfsServer; }
            ];
          };

          hostPkgs =
            if sys.pkgs.system == builtins.currentSystem then
              sys.pkgs
            else
              nixpkgs.legacyPackages.${builtins.currentSystem};

          build = sys.config.system.build;
          buildMin = sysMin.config.system.build;
        in
        {
          pixiecoreServer = hostPkgs.writers.writeBash "pixiecore-server" ''
            export NFS_SERVER=${nfsServer}
            export API_PORT=64182

            export KERNEL=${build.kernel}/bzImage
            export INITRD=${build.netbootRamdisk}/initrd
            export CMDLINE="init=${build.toplevel}/init loglevel=4"

            export KERNEL_MIN=${buildMin.kernel}/bzImage
            export INITRD_MIN=${buildMin.netbootRamdisk}/initrd
            export CMDLINE_MIN="init=${buildMin.toplevel}/init loglevel=4"

            ${hostPkgs.procps}/bin/pkill -f pixiecore-api.ts

            ${hostPkgs.deno}/bin/deno run -A ${./pixiecore-api.ts} &

            sleep 1

            exec ${hostPkgs.pixiecore}/bin/pixiecore \
              api http://127.0.0.1:$API_PORT \
              --debug --dhcp-no-bind \
              --port 64172 --status-port 64172 "$@"
          '';

          nixStore = build.nixStore; # Not used anymore

          squashfsStore = build.squashfsStore;
          squashfsStoreMin = buildMin.squashfsStore;
        };
    };
}
