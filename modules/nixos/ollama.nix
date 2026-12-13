{ pkgs, ... }:

# Local models for the agents. pi's shared config (config/pi/agent/models.json)
# already declares an `ollama` provider at 127.0.0.1:11434, so this only runs
# Ollama there; nothing here knows about the agents. Pull the models that
# provider lists with `ollama pull <id>`.
{
  services.ollama = {
    enable = true;
    host = "127.0.0.1";
    port = 11434;
    # Vulkan runs on the Intel and AMD iGPUs these machines have, without the
    # CUDA or ROCm stacks.
    package = pkgs.ollama-vulkan;
  };
}
