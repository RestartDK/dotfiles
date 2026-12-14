{
  flake.modules.homeManager.omp = _: {
    home.file.".omp/agent/extensions/rex-title.ts" = {
      source = ../../config/omp/agent/extensions/rex-title.ts;
      force = true;
    };
  };
}
