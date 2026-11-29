# Dalbit Ninja: the frog agent

The idea is a frog mapmaker who lives in the game as an actual NPC. You can walk up and talk to it, ask it to follow you or slow down, and see it take an interest in things you didn’t point out. In your developer build, you can also ask it to change the game and try the result without starting over.

## Give the frog a body and a mind

The frog would be a friendly `Npc` spawned through Dalbit Ninja’s existing Tiled soul layer. The current 16×16 frog sprite is enough for a prototype with single-frame rendering. The existing Interact action can open its chat.

**The agent chooses what to do; LÖVE handles how to do it.** If the frog chooses to follow you, that goal lasts until there’s a reason to change it. Lua handles steering, collisions, and animation every frame. The model doesn’t issue individual steps, and you don’t have to tell it to act.

The frog’s decisions draw on three different things:

| Information | Where it comes from |
|---|---|
| **Identity** | A short description you write or have an LLM draft: “Moss is nosy, drawn to quiet corners, and hates breaking a promise.” There’s no need to define a trait for every object or situation. |
| **Current goal** | The game stores the last goal it actually accepted, such as `follow_player`. The goal can come from you or the frog. If it has none, send `none`. |
| **Memories** | Things that actually happened: “The player waited while I explored the last pond.” An LLM could occasionally summarize these. A single experience doesn’t have to become a permanent personality trait. |

The useful constraint is to **define the verbs, not every reason the frog might use them.** Give it actions like *follow*, *investigate*, and *wait*. A nosy frog might detour to a pond when you’re lingering, but stay close when you’re hurrying or asked it not to leave.

## How it notices things and makes decisions

Don’t stream the whole game or call the model on a fixed timer. LÖVE already sees everything it needs. It can use [`Herald`](src/engine/herald.lua) to publish events when a point of interest comes into view, the player enters a new area, the frog loses sight of you, or its current task finishes. An occasional idle check is fine. Nothing changed? No call.

**The game decides what the frog can notice; the model decides what it cares about.** A request is structured data, not a freshly written story:

- **Event:** `poi_noticed`, object `pond_2`, kind `pond`.
- **Relevant state:** The frog is following you. You’re nearby and stopped. Its profile says it likes quiet corners. It remembers you waited at the last pond.
- **Choices:** `keep_current_goal`, `investigate_pond`, or `wait`.

The decision question and action descriptions are written once. Bundle nearby events if several happen together, and include the current facts instead of asking the model to reconstruct the world from a log. While a reply is pending, the frog can keep doing what it was doing. If you’ve already left the area when the answer arrives, Lua can discard it.

[Jev](https://typesafe.ai/blog/introducing-system-one-models-and-jev) is a good candidate for these bounded decisions. It can pick the frog’s next action or interpret what you meant. “Follow me” maps to `follow_player`; “walk a little slower” maps to `decrease_pace`, and the game decides how much one notch is. A conversational LLM handles dialogue and bigger plans. If you ask the frog to leave trail markers and the game has no such feature, that’s a request for the coding agent.

## Chat and the sidecar

An in-game `ChatState` can look like the existing menu. As a first pass, the map stays visible and pauses while you type. Close the panel and the frog can keep working; a speech bubble can show when it has something to say. Chat needs to receive input before global shortcuts such as Escape and `:q`. Replies should keep arriving whether or not the panel is open, and the conversation should follow a stable frog ID rather than a physics body that gets recreated on map changes.

The model process runs beside LÖVE. **You can use the Pi SDK in a Node or Bun sidecar** even though the game is Lua. [Pi RPC](https://github.com/earendil-works/pi/blob/main/packages/coding-agent/docs/rpc.md) is another option; a lightweight helper could also call the model APIs directly. LÖVE just exchanges observations, chat messages, reply chunks, and action results over a local connection.

## Changing the running game

| Change | What happens |
|---|---|
| **Ordinary actions and settings** | “Follow me” and “walk slower” take effect immediately through game actions. Changes such as spawning a prop can be previewed and made undoable. No Lua reload needed. |
| **New behavior or UI** | In developer mode, the agent proposes a staged diff. Review it, run syntax and load checks, then swap the specific module between ticks. A new frog behavior can run on the same NPC and collider. Keep the old implementation for rollback. |
| **Engine or map structure** | Checkpoint what matters, then do a controlled reload. Restore the map, player position, inventory, and persistent objects. Don’t promise to preserve every projectile or physics contact. Chat can stay connected through the sidecar. |

SQLite is an option for storing game checkpoints, not a prerequisite for live changes. **Game checkpoints remember the world; [Pi Durable](https://github.com/earendil-works/pi/tree/main/packages/durable) remembers where the agent’s work left off.** [Ultimate](https://github.com/HazAT/ultimate/blob/main/AGENTS.md#layers-and-how-they-reload) is the closest precedent: reload small parts in place, replace bigger parts when needed, and keep the recovery machinery outside what’s being replaced. [Lurker](https://github.com/rxi/lurker) and [LovePilot](https://github.com/InfiniteLoopRD/lovepilot) show that LÖVE can swap modules, but I’d avoid blanket reloads and arbitrary Lua execution from chat.

## Shipping it to other players

A desktop release can bundle the game and its helper in **one download with one launcher**. Players don’t need to install Node or Pi themselves. You do need a helper build for each supported platform and architecture, plus startup and shutdown handling and, on macOS, signing and notarization. Browser or mobile releases would more likely use a hosted service or a platform-native integration.

Bring-your-own-key is viable: players enter a provider key in Settings, the helper stores it in the OS credential store where available, and requests go directly to the provider. Make it opt-in, explain what chat and observations leave the machine, and let the frog fall back to ordinary NPC behavior if there’s no key or connection. Ship the frog’s game actions to players; keep source editing and hot reload in the developer build.

**The first moment I’d want to play:** Say “follow me,” then “a little slower,” and see the same frog change pace. Later, stop by an unfamiliar pond and see whether it decides to investigate on its own. That tests both halves of the idea: the frog listens to you, and it has a life when you aren’t talking to it.
