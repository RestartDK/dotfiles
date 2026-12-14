import type { ExtensionAPI } from "@oh-my-pi/pi-coding-agent";

// Resolve the block, not the active tab: the user may have switched tabs while
// OMP was generating the title. An empty label asks Rex to restore its default.
const updateTab = `
local args = rex.args
local view = assert(rex.session.view({}))
local target, previous
for _, window in ipairs(view.windows) do
  if window.window_id == args.window then previous = window end
  for _, layer in ipairs(window.layers) do
    for _, block in ipairs(layer.blocks) do
      if block.block_id == rex.block_id then target = window end
    end
  end
end

if previous and previous ~= target and previous.label == args.last then
  assert(rex.session.set_window_label({ window_id = previous.window_id, label = "" }))
end
if not target then return end
local id = target.window_id
local expected = target == previous and args.last or "Window " .. id:sub(-8)
if target.label ~= expected then return end
assert(rex.session.set_window_label({ window_id = id, label = args.title }))
if args.title ~= "" then print(id) end
`;

export default function (pi: ExtensionAPI) {
  const block = process.env.REX_BLOCK;
  if (!block) return;

  let window = "";
  let last = "";
  let observed = "";
  let pending: Promise<void> | undefined;
  let stopped = false;

  const update = async (title: string) => {
    if (title === last) return;
    const args = JSON.stringify({ window, last, title });
    const result = await pi.exec("rex", ["do", "-b", block, "-e", updateTab, "--args", args], {
      timeout: 900,
    });
    if (result.code !== 0) {
      pi.logger.warn("Could not update Rex tab", { error: result.stderr });
      return;
    }
    window = result.stdout.trim();
    last = title;
  };

  function sync() {
    if (stopped || pending) return;
    const name = pi.getSessionName() ?? "";
    if (name === observed) return;
    observed = name;
    const title = Array.from(name.replace(/\p{Cc}/gu, " ").trim())
      .slice(0, 128)
      .join("")
      .trimEnd();
    pending = update(title).finally(() => {
      pending = undefined;
    });
    return pending;
  }

  pi.on("session_start", (_event, ctx) => {
    if (ctx.mode !== "tui" || ctx.agent.kind !== "main") return;
    // Automatic titles arrive asynchronously, without a session-switch event.
    ctx.setInterval(sync, 1000);
    return sync();
  });

  pi.on("session_shutdown", async () => {
    stopped = true;
    await pending;
    if (window) await update("");
  });
}
