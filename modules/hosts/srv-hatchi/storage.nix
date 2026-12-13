{
  flake.modules.nixos.srv-hatchi-storage =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      users.groups.media.gid = 1600;
      systemd.services = lib.mkMerge [
        (lib.genAttrs config.my.hatchi.stateUnits (_: {
          requires = [ config.my.hatchi.secretService ];
          after = [ config.my.hatchi.secretService ];
          partOf = [ config.my.hatchi.secretService ];
          unitConfig = {
            RequiresMountsFor = [ "/srv" ];
            AssertPathIsMountPoint = "/srv";
          };
        }))
        (lib.genAttrs config.my.hatchi.mediaUnits (_: {
          requires = [ "hatchi-media-directories.service" ];
          after = [ "hatchi-media-directories.service" ];
        }))
        {
          hatchi-media-directories = {
            requires = [ config.my.hatchi.secretService ];
            after = [ config.my.hatchi.secretService ];
            partOf = [ config.my.hatchi.secretService ];
            unitConfig = {
              RequiresMountsFor = [ "/srv" ];
              AssertPathIsMountPoint = "/srv";
            };
            serviceConfig.Type = "oneshot";
            script = ''
              ${pkgs.coreutils}/bin/install -d -m 2770 -o root -g media /srv/media/{movies,tvshows,books,downloads}
            '';
          };
        }
      ];
    };

}
