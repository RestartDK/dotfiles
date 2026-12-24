{
  inputs.dotfiles.url = "path:../../..";
  outputs = { dotfiles, ... }: { deploy = dotfiles.vpsDeploy; };
}
