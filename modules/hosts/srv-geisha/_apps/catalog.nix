let
  domain = "danielkumlin.com";
  origin = name: "https://${name}.${domain}";
  local = port: "http://127.0.0.1:${toString port}";
in
rec {
  capstone = {
    bin = "capstone";
    host = "capstone";
    port = 13101;
    stores = [ "capstone-postgres" ];
  };
  holodeck-backend = {
    bin = "backend";
    host = "api.holodeck";
    port = 13102;
    stores = [
      "holodeck-postgres"
      "holodeck-redis"
    ];
    environment = {
      SESSION_COOKIE_SECURE = "true";
      WEBAPP_ORIGIN = origin "holodeck";
      BACKEND_PUBLIC_URL = origin "api.holodeck";
      OTEL_SDK_DISABLED = "true";
    };
  };
  holodeck-webapp = {
    bin = "webapp";
    host = "holodeck";
    port = 13103;
    environment.BACKEND_PROXY_TARGET = local holodeck-backend.port;
    envFile = false;
  };
  flox-webapp.host = "flox";
  flox-backend = {
    bin = "backend";
    host = "api.flox";
    port = 13104;
    stores = [
      "flox-postgres"
      "flox-redis"
    ];
    environment = {
      BACKEND_STARTUP_SEED_MODE = "off";
      STATE_DB_FALLBACK_TO_MEMORY = "0";
      ML_URL = local flox-ml.port;
      BACKEND_PUBLIC_URL = origin "api.flox";
    };
  };
  flox-ml = {
    bin = "ml";
    host = "ml.flox";
    port = 13105;
    envFile = false;
  };
  flox-worker = {
    bin = "worker";
    stores = [
      "flox-redis"
      "flox-postgres"
    ];
    environment.ML_URL = local flox-ml.port;
  };
  flox-classifier = {
    bin = "classifier";
    stores = [ "flox-redis" ];
    state = true;
  };
  flox-simulator = {
    bin = "simulator";
    environment.SIM_BACKEND_URL = local flox-backend.port;
    envFile = false;
  };
  dandori-web.host = "web.dandori";
  dandori-server = {
    bin = "server";
    host = "api.dandori";
    port = 13106;
    stores = [ "dandori-postgres" ];
    environment = {
      BETTER_AUTH_URL = origin "api.dandori";
      CORS_ORIGIN = origin "web.dandori";
    };
  };
  offline-leetcode = {
    bin = "offline-leetcode";
    host = "offline-leetcode";
    port = 13107;
    credential = true;
    envFile = false;
  };
  signscribe = {
    bin = "signscribe";
    host = "signscribe";
    port = 13108;
    credential = true;
  };
  bugpoint-client = {
    host = "bugpoint";
    restricted = true;
  };
  bugpoint-mcp = {
    bin = "mcp";
    host = "api.bugpoint";
    port = 13109;
    state = true;
    restricted = true;
    envFile = false;
    environment.BUGPOINT_UI_URL = origin "bugpoint";
  };
  complai = {
    bin = "compl.ai";
    host = "complai";
    port = 13110;
    restricted = true;
    state = true;
  };
  playora = {
    bin = "playora";
    host = "playora";
    aliases = [ "codex-hackathon" ];
    port = 13111;
  };
  oncall-client.host = "oncall";
  oncall-server = {
    bin = "server";
    port = 13112;
    environment.PUBLIC_ORIGIN = origin "oncall";
  };
}
