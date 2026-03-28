# Agent Creation Guide

How to build specialized AI agents for lil-agents dock characters.

---

## 1. Architecture Overview

### How agent mode works

Each dock character (Bruce, Jazz) runs its own `ClaudeSession` -- a wrapper around a Claude CLI process launched with `--input-format stream-json` and `--output-format stream-json`. The system prompt injection point is the Claude CLI's `-p` flag combined with a `--system-prompt` argument (or by prepending the system prompt as the first user message via the stream-json protocol).

The flow:

```
User clicks character
  -> WalkerCharacter.handleClick()
  -> openPopover()
  -> ClaudeSession created (if nil)
  -> ClaudeSession.start() resolves claude binary path
  -> launchProcess() spawns `claude -p --output-format stream-json ...`
  -> System prompt from AgentMode injected into process arguments
  -> User types in TerminalView input field
  -> TerminalView.onSendMessage calls ClaudeSession.send()
  -> ClaudeSession writes JSON to stdin pipe
  -> Claude CLI streams NDJSON responses back
  -> ClaudeSession parses lines, fires callbacks (onText, onToolUse, onToolResult, onTurnComplete)
  -> WalkerCharacter.wireSession() routes callbacks to TerminalView for rendering
  -> Thinking bubble shown while isBusy, completion bubble on turnComplete
```

### File map

| File | What it does |
|------|-------------|
| `LilAgentsApp.swift` | App entry point, AppDelegate, menu bar setup (character toggles, themes, display selection) |
| `LilAgentsController.swift` | Creates Bruce and Jazz, runs CVDisplayLink tick loop, manages dock geometry and character updates |
| `WalkerCharacter.swift` | One character instance. Owns: AVPlayer for walk animation, popover window, TerminalView, ClaudeSession, thinking/completion bubbles, walk state machine |
| `ClaudeSession.swift` | Spawns Claude CLI as a child process. Manages stdin/stdout pipes, NDJSON parsing, message history. Callbacks for text, tools, errors, completion |
| `TerminalView.swift` | NSView with scrollable text output + input field. Renders markdown, handles user submission, displays tool use/results |
| `PopoverTheme.swift` | Visual theme system (Peach, Midnight, Cloud, Moss). Font, color, corner radius presets |
| `CharacterContentView.swift` | NSView host for the character's AVPlayerLayer. Pixel-accurate hit testing via CGWindowListCreateImage |
| `AgentPrompts/` | Directory for `.md` system prompt files (one per agent mode) |
| `Resources/` | Bundle resources for agent prompts and other assets |

### Key classes and their relationships

```
AppDelegate
  -> LilAgentsController (owns characters array)
       -> WalkerCharacter[0] "Bruce"
       -> WalkerCharacter[1] "Jazz"
            each owns:
              -> ClaudeSession (Claude CLI process + NDJSON parser)
              -> TerminalView (chat UI)
              -> PopoverTheme (visual style)
              -> NSWindow (popover), NSWindow (thinking bubble)
```

---

## 2. How to Create a New Agent

### Step-by-step checklist

#### Step 1: Write the system prompt

Create a new `.md` file in `LilAgents/AgentPrompts/`. Name it after the agent mode:

```
LilAgents/AgentPrompts/design-translator.md
LilAgents/AgentPrompts/code-reviewer.md
LilAgents/AgentPrompts/debug-partner.md
```

Use the template from `docs/AGENT-PROMPT-TEMPLATE.md` (see below). The system prompt is plain text that gets passed to Claude CLI. It defines the agent's personality, workflow, and output format.

#### Step 2: Add the prompt file to Xcode resources

1. In Xcode, right-click the `AgentPrompts` group
2. Select "Add Files to LilAgents..."
3. Select your `.md` file
4. Make sure "Add to target: LilAgents" is checked
5. Verify the file appears under "Build Phases > Copy Bundle Resources"

#### Step 3: Register the agent mode

In the agent mode registry (to be created as `AgentMode.swift`), add your mode:

```swift
enum AgentMode: String, CaseIterable {
    case general       // No system prompt, vanilla Claude
    case designTranslator = "design-translator"
    case codeReviewer  = "code-reviewer"
    case debugPartner  = "debug-partner"

    var displayName: String {
        switch self {
        case .general: return "General"
        case .designTranslator: return "Design Translator"
        case .codeReviewer: return "Code Reviewer"
        case .debugPartner: return "Debug Partner"
        }
    }

    /// Filename of the .md prompt in AgentPrompts/
    var promptFilename: String? {
        switch self {
        case .general: return nil
        default: return rawValue
        }
    }

    func loadSystemPrompt() -> String? {
        guard let filename = promptFilename,
              let url = Bundle.main.url(forResource: filename, withExtension: "md", subdirectory: "AgentPrompts"),
              let content = try? String(contentsOf: url) else { return nil }
        return content
    }
}
```

#### Step 4: Wire the system prompt into ClaudeSession

In `ClaudeSession.launchProcess()`, the system prompt needs to be passed as a CLI argument. Add a `systemPrompt` property to `ClaudeSession` and inject it into the process arguments:

```swift
// In ClaudeSession
var systemPrompt: String?

// In launchProcess(), add to proc.arguments:
if let prompt = systemPrompt {
    proc.arguments?.append(contentsOf: ["--system-prompt", prompt])
}
```

#### Step 5: Add menu integration

In `LilAgentsApp.swift`, add a submenu under each character for selecting agent mode. When the user picks a mode, set it on the character's `ClaudeSession` (terminating and restarting the session if needed).

#### Step 6: Build and test

1. Build the project (Cmd+B)
2. Run the app
3. Click a character to open the popover
4. Select the agent mode from the menu
5. Test the conversation flow -- the agent should follow its system prompt's workflow

### Quick validation checklist

- [ ] `.md` file exists in `AgentPrompts/`
- [ ] File is added to Xcode target's "Copy Bundle Resources"
- [ ] Agent mode registered in `AgentMode` enum
- [ ] `displayName` set for menu
- [ ] `promptFilename` returns correct filename (without extension)
- [ ] System prompt loads without error (`loadSystemPrompt()` returns non-nil)
- [ ] Claude CLI receives the system prompt (check stderr in debug)
- [ ] Agent follows the prompt's conversation flow

---

## 3. Agent Ideas Catalog

Each of these can be built with the same pattern: write a system prompt `.md`, register, wire up.

### Design Translator (in progress)
Interviews you about a design idea in plain language, asks about mood/audience/constraints, then generates a structured design spec with colors, typography, layout, and component hierarchy. Uses file tools to write the spec to disk.

### Code Reviewer
Takes a file path or paste, reviews against a configurable style guide. Asks about project conventions first (tabs vs spaces, naming, error handling philosophy). Outputs a structured review with severity levels (critical/high/medium/low) and specific line references. Uses Read tool to examine code, Grep to find patterns.

### Content Writer
Interviews for voice and tone before writing anything. Asks: who's the audience? what's the goal? what's your natural voice like? Then drafts in your style with clear structure. Outputs the draft plus a brief rationale for tone choices. Uses Write tool to save drafts.

### Research Scout
Takes a vague question ("what's the state of WebGPU adoption?"), breaks it into sub-questions, uses Bash/WebSearch to gather data, then returns a structured brief with: summary, key findings (with sources), open questions, and recommended next steps. Always cites where information came from.

### Debug Partner
Structured debugging interview. Asks: what did you expect? what happened instead? when did it last work? Then walks through reproduce -> isolate -> hypothesize -> test -> fix. Uses Read and Bash tools to examine code and run tests. Never jumps to solutions before understanding the problem.

### API Designer
Interviews about the domain, consumers, and constraints. Asks: who calls this API? what data do they need? what are the error cases? Generates an OpenAPI spec with endpoints, request/response schemas, error codes, and auth requirements. Uses Write tool to output the spec file.

### Meeting Prep
Takes a meeting context (who, what, why), researches the attendees and topics, then outputs: 3-5 talking points, questions to ask, potential objections to prepare for, and a one-paragraph desired outcome. Short and scannable -- designed for a 2-minute read before walking in.

### Pitch Refiner
Takes a rough idea and stress-tests it. Plays devil's advocate: "who's the customer?", "why now?", "what's the unfair advantage?", "what kills this?". After the grilling, outputs a tightened one-pager with the strongest version of the pitch. Deliberately uncomfortable -- its job is to find the holes.

### Commit Narrator
Reviews staged git changes (uses Bash to run `git diff --cached`), asks about the intent behind the changes, then writes a conventional commit message with a clear subject line and body. Understands commit message conventions and refuses to write vague messages like "fix stuff".

### Learning Companion
Takes a topic you want to learn, assesses your current level with 2-3 questions, then builds a micro-curriculum. Each session is one concept explained simply, one exercise, one connection to something you already know. Tracks progress across conversations using the message history.

### Refactor Planner
Takes a messy file or module, reads it with the Read tool, identifies code smells (long methods, deep nesting, duplicated logic, unclear naming), then outputs a step-by-step refactoring plan ordered by risk. Each step is small enough to be a single commit. Never rewrites everything at once.

---

## 4. Design Principles for Good Agent Prompts

These principles come from what makes dock-sized AI conversations actually useful. The popover is 420x310 pixels. Every word costs screen real estate.

### Be conversational, not clinical
Bad: "Please provide the design requirements for your interface."
Good: "what are you building? give me the one-sentence version."

The agent lives on your dock. It should feel like tapping a coworker on the shoulder, not filling out a form.

### One question at a time
The popover is small. If you ask three things at once, the user has to scroll to see them all and the conversation gets tangled. Ask one thing. Wait. Ask the next thing based on the answer.

### Have opinionated defaults
Don't ask "what font size do you want?" if 16px is right for 90% of cases. Say "I'll use 16px base -- want to adjust?" The agent should carry opinions so the user doesn't have to make every micro-decision.

### Use tools proactively
If the agent needs to read a file, it should just read it. If it needs to write output, it should write it. Don't ask "would you like me to save this?" -- save it and tell the user where it went. The Claude CLI has tool access; the agent prompt should instruct the model to use tools without waiting for permission.

### Output a structured artifact
Every agent conversation should end with something concrete: a spec file, a review document, a commit message, a research brief. The system prompt should define what that artifact looks like and instruct the model to produce it. "Interesting conversation" is not a deliverable.

### Keep messages short
This is a dock popover, not a full IDE. Messages should be 2-4 sentences max for questions. Output artifacts can be longer but should use clear headers and bullet points. If the agent is writing a wall of text, the prompt needs tighter constraints.

### Feel like a friend, not a consultant
No "certainly!", no "I'd be happy to help!", no corporate filler. Direct, warm, slightly opinionated. The kind of person you'd actually want to interrupt your work to talk to.

### Give the agent a clear stopping point
The prompt should define when the agent is "done." After writing the spec? After the user approves the review? Without a clear end state, conversations drift. The agent should know when to say "all set, here's your [artifact]" and stop.

---

## 5. Future: Multi-Character Specialization

The current architecture already supports this. Bruce and Jazz are independent `WalkerCharacter` instances, each with their own `ClaudeSession`. Today they both run vanilla Claude. Tomorrow:

**Bruce = your design eye.** Always loaded with the Design Translator prompt. Click him when you need to think through a UI, pick colors, or spec out a component. His green accent color already feels like a creative tool.

**Jazz = your code reviewer.** Always loaded with the Code Reviewer prompt. Click her when you've written something and want a second opinion. Her orange accent color signals "attention needed."

The vision: each dock character becomes a different specialist. You build a personal team of agents that live on your dock. You don't open an app or switch context -- you click the one you need, they walk over, and the conversation starts.

To get there:
1. Each `WalkerCharacter` stores its assigned `AgentMode`
2. The menu bar shows the mode per character (e.g., "Bruce (Design Translator)")
3. Right-clicking a character lets you reassign its mode
4. The system prompt loads on session creation, not on every message
5. New characters can be added with new walk animations -- each one a new specialist on your dock

The constraint is physical space. The dock fits 2-3 characters comfortably. That's actually a feature: it forces you to pick the 2-3 agents you actually use, not hoard 50 you never open. Your dock team is your real workflow, visible and ready.
