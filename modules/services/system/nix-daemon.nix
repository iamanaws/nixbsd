/*
  Declares what makes the nix-daemon work on systemd.

  See also
   - nixos/modules/config/nix.nix: the nix.conf
   - nixos/modules/config/nix-remote-build.nix: the nix.conf
*/
{
  config,
  lib,
  pkgs,
  ...
}:

with lib;

let

  cfg = config.nix;

  nixPackage = cfg.package.out;
in
{
  ###### interface

  options = {

    nix = {
      # Environment variables for running Nix.
      envVars = mkOption {
        type = types.attrs;
        internal = true;
        default = { };
        description = "Environment variables used by Nix.";
      };
    };
  };

  ###### implementation

  config = mkIf cfg.enable (mkMerge [
    {
      environment.systemPackages = [
        nixPackage
        pkgs.nix-info
        pkgs.gitMinimal
      ]
      ++ optional (config.programs.bash.completion.enable) pkgs.nix-bash-completions;

      services.tempfiles.specs = [
        {
          root = "/nix/var/nix";
          extraFlags = [
            "-d"
            "-e"
            "-U"
          ];
          text = ".\n\tdaemon-socket type=dir uname=root gname=root mode=0755";
        }
      ];

      # Set up the environment variables for running Nix.
      environment.sessionVariables = cfg.envVars;

      # Legacy configuration conversion.
      nix.settings.sandbox-fallback = false;
      # OpenBSD has no Nix build sandbox implementation.
      nix.settings.sandbox = mkIf pkgs.stdenv.hostPlatform.isOpenBSD (mkDefault false);
      nix.settings.sandbox-paths = [ "/bin/sh=${lib.getExe pkgs.pkgsStatic.bash}" ];

    }
    (mkIf (!config.boot.isJail) {
      nix.settings.build-users-group = mkIf pkgs.stdenv.hostPlatform.isOpenBSD (mkDefault "nixbld");
      init.services.nix-daemon = {
        description = "nix daemon for a multi-user store";
        dependencies = [
          "FILESYSTEMS"
          "tempfiles"
        ];

        path = with pkgs; [ nixPackage ] ++ optionals cfg.distributedBuilds [ gzip ];
        environment = cfg.envVars // {
          CURL_CA_BUNDLE = "/etc/ssl/certs/ca-certificates.crt";
        };

        startType = "foreground";
        startCommand = [ "${nixPackage}/bin/nix-daemon" ];

        # THIS IS A HACK
        preStop = ''
          kill -INT $(cat ''${pidfile-/dev/null}) &>/dev/null || true
        '';

      };
    })
  ]);
}
