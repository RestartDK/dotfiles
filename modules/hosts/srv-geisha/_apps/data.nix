let
  root = "/srv/geisha/apps";
  units = [
    "srv-geisha.mount"
    "geisha-data.service"
  ];
in
{
  inherit root;

  # Assertions (not Conditions): a failed restore must also stop dependent writers.
  restored = name: {
    after = units;
    bindsTo = units;
    unitConfig = {
      AssertFileNotEmpty = [ "/var/lib/geisha/restored/${name}" ];
      AssertPathIsMountPoint = "/srv/geisha";
      AssertPathIsReadWrite = "/srv/geisha";
    };
  };

  secrets = {
    after = [ "opnix-secrets.service" ];
    requires = [ "opnix-secrets.service" ];
  };
  runtime = "/run/geisha-onepassword";
}
