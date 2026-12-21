# linux/amd64 platform manifests, not moving tags.
{
  postgres18 = "docker.io/library/postgres@sha256:07315615d76e42127d2030b527f049d8a0af49e64f2b6fe6fcde26f9ce4bf786"; # postgres:18
  postgres15 = "docker.io/library/postgres@sha256:214e313d7c40ae310772ea60c4c677643d3a14cc9040dd8f69c04c87e615ff60"; # postgres:15
  redis7 = "docker.io/library/redis@sha256:f8dada23a30c9fb17a076b41caffd5e0fa2f9cb8e8d4fbd6a433fff301b7a102"; # redis:7
  rustdesk = "docker.io/rustdesk/rustdesk-server@sha256:5c5d42feed1c85c54ffebaaf478dc2551e3efbab1b9ea97bc8bed5815f8c1d54"; # rustdesk/rustdesk-server:latest
  excalidraw = "docker.io/excalidraw/excalidraw@sha256:4542f30bea392b833822d0e7db4fa2220e6706ca962c082add2665159fa91758"; # excalidraw/excalidraw:latest
  umamiDb = "docker.io/library/postgres@sha256:5431b29c59f807043386076eca4cada025b77cf0a4210578a98ec39f833ad9d9"; # postgres:15-alpine
  umami = "ghcr.io/umami-software/umami@sha256:96c87448ca3c5f5d25a9fabe0a23e6ff0477f75cc6eb0a6faeced8589c37cc34"; # ghcr.io/umami-software/umami:3.0.3
  sparkyDb = "docker.io/library/postgres@sha256:1b13c640ae11f2f165d1e89667e5862b0017baf4c80fec2fb7377d86319859ba"; # postgres:18.3-alpine
  sparkyServer = "docker.io/codewithcj/sparkyfitness_server@sha256:453a64787dc75f72e86c271748e37813985d85d53e194f53710a98ca667fa5b4"; # codewithcj/sparkyfitness_server:v1.11.0
  sparkyFrontend = "docker.io/codewithcj/sparkyfitness@sha256:36efa14cf528ce4e05b388cd144a93c7ca978f64a8e16efc9c744e94784e6542"; # codewithcj/sparkyfitness:v1.11.0
}
