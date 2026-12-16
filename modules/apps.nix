{
  flake.modules.nixos.apps =
    { pkgs, ... }:

    {
      environment.systemPackages = with pkgs; [
        git
        curl
        wget
        vim
        neovim
        zsh
        starship
        openssh
        gnupg

        google-chrome
        spotify
        _1password-cli
        _1password-gui
        slack
        discord

        docker-compose
        docker-buildx

        pciutils
        usbutils
        htop
        btop
        tree
        jq
        yq
        ripgrep
        fd
        eza
        fzf
        bat
        unzip
        zip
        rsync

        nodejs
        bun
        go
        rustup
        python3
        uv
        poetry
        lazygit
      ];
    };

}
