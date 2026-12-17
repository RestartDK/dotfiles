{
  flake.modules.darwin.sudo-touch-id = {
    security.pam.services.sudo_local = {
      touchIdAuth = true;
      reattach = true;
    };
  };
}
