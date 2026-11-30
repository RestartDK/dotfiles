import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";

export default function hcSession(pi: ExtensionAPI): void {
  const address = process.env.HC_TERMINAL_ID;
  if (!address) return;
  let reported = "";
  async function publish(ctx: ExtensionContext): Promise<void> {
    const file = ctx.sessionManager.getSessionFile();
    if (!file || file === reported) return;
    try {
      const result = await pi.exec(
        "hc",
        [
          "label",
          address,
          "pi.session.file=" + file,
          "pi.session.id=" + ctx.sessionManager.getSessionId(),
        ],
        { timeout: 3000 },
      );
      if (result.code === 0) {
        reported = file;
        return;
      }
    } catch {}
    if (ctx.hasUI)
      ctx.ui.notify(
        "Could not publish this Pi session to hc. Scatter cannot save its resume reference yet.",
        "warning",
      );
  }
  pi.on("session_start", async (_event, ctx) => {
    await publish(ctx);
  });
  pi.on("agent_settled", async (_event, ctx) => {
    await publish(ctx);
  });
}
