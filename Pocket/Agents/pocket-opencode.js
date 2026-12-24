// Pocket's OpenCode plugin. It turns OpenCode's own events into the same notes the
// other agents' hooks write, by running pocket-hook.sh. It only watches: it never
// changes a session, and it passes on no prompts, commands or file contents.
import { spawn } from "node:child_process"
import { homedir } from "node:os"
import { join } from "node:path"

const hook = join(homedir(), ".pocket", "bin", "pocket-hook.sh")

const states = {
  "session.created": "idle",
  "session.execution.started": "working",
  "session.tool.input.started": "working",
  "permission.asked": "needs_approval",
  "permission.replied": "working",
  "form.created": "needs_approval",
  "form.replied": "working",
  "form.cancelled": "working",
  "session.execution.succeeded": "done",
  "session.execution.failed": "failed",
  "session.execution.interrupted": "idle",
  "session.deleted": "remove",
}

// Events that say something about one session only, not about the session that started it.
const ownEvents = /^session\.(created|deleted|execution\.)/

function runHook(state, event) {
  return new Promise((resolve) => {
    const child = spawn(hook, ["opencode", state], { stdio: ["pipe", "ignore", "ignore"], timeout: 5000 })
    child.on("error", resolve)
    child.on("close", resolve)
    child.stdin.on("error", () => {})
    child.stdin.end(JSON.stringify(event))
  })
}

export default {
  id: "pocket-status",
  setup(ctx) {
    const stopper = new AbortController()
    const known = new Map()
    // Questions you haven't answered yet, listed by session. Other tools carry on meanwhile.
    const questions = new Map()

    // Remembers each session's folder and parent, so a deleted one can still be named.
    async function look(id) {
      if (!known.has(id)) {
        const session = await ctx.session.get({ sessionID: id })
        known.set(id, { parent: session.parentID, folder: session.location.directory })
      }
      return known.get(id)
    }

    // Notes questions asked and answered, and says whether any are still open.
    function isWaiting(id, state, { type, data }) {
      const open = questions.get(id) ?? new Set()
      questions.set(id, open)
      if (state === "needs_approval") open.add(data.form?.id ?? data.id)
      else if (type === "permission.replied") open.delete(data.requestID)
      else if (type.startsWith("form.")) open.delete(data.id)
      else if (state !== "working") questions.delete(id)
      return open.size > 0
    }

    async function handle(event) {
      const state = states[event.type]
      let id = event.data.sessionID ?? event.data.form?.sessionID
      if (!state || !id) return
      let session = await look(id)
      // Every deleted session is forgotten here, also the ones this copy has nothing to say about.
      if (state === "remove") known.delete(id)
      if (session.parent && ownEvents.test(event.type)) return
      while (session.parent) {
        id = session.parent
        session = await look(id)
      }
      // OpenCode loads this plugin once per folder, and every copy hears every event.
      if (session.folder !== ctx.location.directory) return
      if (isWaiting(id, state, event) && state === "working") return
      await runHook(state, { session_id: id, cwd: session.folder, tool_name: event.data.name ?? event.data.action })
    }

    async function watch() {
      const types = Object.keys(states)
      for await (const event of ctx.event.subscribe({ types, signal: stopper.signal })) {
        await handle(event).catch(() => {})
      }
    }

    watch().catch(() => {})
    return () => stopper.abort()
  },
}
