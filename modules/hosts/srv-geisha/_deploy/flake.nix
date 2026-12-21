{
  # deploy-rs always reads #deploy. Never put this profile in the fleet's
  # node set, even when the host is ready. Use the parent flake's inputs.
  inputs.dotfiles.url = "path:../../../..";
  outputs = { dotfiles, ... }: { deploy = dotfiles.geishaDeploy; };
}
