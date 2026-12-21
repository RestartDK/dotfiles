# The host owns the mount and the identity check. Never fall back to the root disk.
{
  root = "/srv/geisha/apps";
  units = [
    "srv-geisha.mount"
    "geisha-data.service"
  ];
  assertions = {
    AssertPathIsMountPoint = "/srv/geisha";
    AssertPathIsReadWrite = "/srv/geisha";
  };
}
