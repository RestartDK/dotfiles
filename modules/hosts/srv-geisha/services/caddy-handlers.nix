{
  flake.modules.nixos.srv-geisha =
    { lib, ... }:
    {
      options.geisha.caddy = {
        forwardAuth = lib.mkOption {
          type = lib.types.functionTo lib.types.lines;
          readOnly = true;
          default = port: ''
            forward_auth 127.0.0.1:${toString port} {
              uri /verify
            }
          '';
        };
        spa = lib.mkOption {
          type = lib.types.functionTo lib.types.lines;
          readOnly = true;
          default = package: ''
            root * ${package}
            try_files {path} /index.html
            file_server
          '';
        };
      };
    };
}
