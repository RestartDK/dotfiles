# The host owns the mount and the identity check. Never fall back to the root disk.
{
  root = "/srv/geisha/apps";
  units = [
    "srv-geisha.mount"
    "geisha-data.service"
  ];
  assertions = name: {
    # Root-owned operator attestation, never created by a generation or a service.
    AssertFileNotEmpty = "/var/lib/geisha/restored/${name}";
    AssertPathIsMountPoint = "/srv/geisha";
    AssertPathIsReadWrite = "/srv/geisha";
  };
}
