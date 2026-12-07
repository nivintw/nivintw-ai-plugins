# nivintw-ai-plugins

Tyler Nivin's AI coding agent plugins (Claude Code & Antigravity) — a scriptable
terminal-recording toolkit and a human + AI development workflow. Register the plugins,
then just ask your agent.

## Plugins

Three plugins — twelve commands and a worktree-safety hook.

<div class="grid cards" markdown>

-   :material-console-line: **[castify](castify.md)** <span data-version="castify"></span>

    ---

    Scriptable asciinema recordings. Script every keystroke and pause instead of performing
    a session live, so casts are reproducible and deterministic — and so you can record
    interactive TUIs like `fzf`, `less`, and `vim` at all.

    [`/castify:record-terminal-casts`](castify.md#commands)

-   :material-source-pull: **[dev-kit](dev-kit/index.md)** <span data-version="dev-kit"></span>

    ---

    A human + AI teaming development workflow. Take a change from idea to a reviewed PR,
    track the work as issues, pick what to do next, and keep your local clone and docs tidy
    — with the human in control at the ends.

    [`/dev-kit:ship`](dev-kit/ship.md) · [`/dev-kit:review-pr`](dev-kit/review-pr.md) ·
    [11 commands total](dev-kit/index.md#commands)

-   :material-shield-check-outline: **[worktree-guard](worktree-guard.md)**
    <span data-version="worktree-guard"></span>

    ---

    A safety net for git-worktree work. One `PreToolUse` hook that blocks an accidental
    write to the **parent checkout** while you're in a worktree — editing main's copy
    instead of the worktree's. Inert outside a worktree; fail-open on any error.

    No commands — [install it and it just watches](worktree-guard.md#install).

</div>

## Install

=== "Claude Code (marketplace)"

    ```text
    # add the marketplace
    /plugin marketplace add nivintw/nivintw-ai-plugins
    # install a plugin
    /plugin install castify@nivintw-ai-plugins
    /plugin install dev-kit@nivintw-ai-plugins
    /plugin install worktree-guard@nivintw-ai-plugins
    ```

=== "Claude Code (local clone)"

    Point the marketplace at the directory instead of the GitHub repo:

    ```text
    /plugin marketplace add ~/workspace/nivintw-ai-plugins
    ```

    Then install plugins the same way as above.

=== "Antigravity (local clone)"

    Clone the repo and point `~/.gemini/config/plugins.json` at its `plugins/` directory
    (excluding Claude-only `worktree-guard`):

    ```json
    {
      "entries": [
        {
          "path": "~/workspace/nivintw-ai-plugins/plugins",
          "exclude": ["worktree-guard"]
        }
      ]
    }
    ```

Once installed, just ask your agent for what you want — the skills activate on their own;
there's nothing else to configure.
