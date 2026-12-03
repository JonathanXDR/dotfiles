# Architecture

How this dotfiles system is organized, how data flows through it, and where to start when navigating the codebase.

> [!TIP]
> New here? Start with [Bird's Eye View](#-birds-eye-view) for the big picture, skim [Key Concepts](#-key-concepts) for the mental model, and jump to [Entry Points](#%EF%B8%8F-entry-points) when you know what you want to change.

## 🦅 Bird's Eye View

This is a **macOS dotfiles system built on [chezmoi](https://chezmoi.io)** running in **symlink mode**. chezmoi symlinks plain configuration files into `$HOME`, renders the Go-templated ones as real copies, downloads the declared Agent Skills, and runs idempotent setup scripts. Secrets come from the macOS Keychain at apply time. Sensitive directories (SSH, GPG, kube) point straight at iCloud Drive, which makes iCloud the single source of truth for those keys.

```text
┌─── chezmoi init ────────────────────────────────────────────────────────────────────────────────────────────────┐
│                                                                                                                 │
│     ┌──────────────────────────────────────┐                 ┌──────────────────────────────────────┐           │
│     │ iCloud Drive                         │                 │ Interactive prompts                  │           │
│     │ config.toml                          │                 │                                      │           │
│     │                                      │                 │ (fallback if no config.toml found)   │           │
│     └───────────────────┬──────────────────┘                 └───────────────────┬──────────────────┘           │
│                         └───────────────────────────┬────────────────────────────┘                              │
│                                                     v                                                           │
│                            ┌─────────────────────────────────────────────────┐                                  │
│                            │ chezmoi.toml [data]                             │                                  │
│                            │ email, name, gpg_key,                           │                                  │
│                            │ icloud_secrets, ...                             │                                  │
│                            └─────────────────────────────────────────────────┘                                  │
│                                                                                                                 │
└─────────────────────────────────────────────────────────────────────────────────────────────────────────────────┘

┌─── chezmoi apply ───────────────────────────────────────────────────────────────────────────────────────────────┐
│                                                                                                                 │
│     ┌──────────────────────────────┐           ┌──────────────────────────────┐                                 │
│     │ chezmoi.toml                 │           │ .chezmoidata.toml            │                                 │
│     │ [data]                       │  ──────>  │ (defaults)                   │                                 │
│     └──────────────────────────────┘           └───────────────┬──────────────┘                                 │
│                                                          merged data                                            │
│                     ┌────────────────────────────────────┼─────────────────────────────────┐                    │
│                     v                                    v                                 v                    │
│     ┌──────────────────────────────┐     ┌──────────────────────────────┐     ┌────────────────────────┐        │
│     │ dot_* files                  │     │ symlink_*.tmpl               │     │ .chezmoiscripts        │        │
│     │ (symlinked or rendered)      │     │ (iCloud paths)               │     │ (run_* scripts)        │        │
│     └───────────────┬──────────────┘     └───────────────┬──────────────┘     └────────────┬───────────┘        │
│                     v                                    v                                 v                    │
│     ┌──────────────────────────────┐     ┌──────────────────────────────┐     ┌────────────────────────┐        │
│     │ ~/.zshrc                     │     │ ~/.ssh    → iCloud           │     │ Homebrew               │        │
│     │ ~/.exports                   │     │ ~/.gnupg  → iCloud           │     │ mise toolchain         │        │
│     │ ~/.npmrc                     │     │ ~/.kube   → iCloud           │     │ permissions            │        │
│     │ ~/.gitconfig                 │     │                              │     │ keychain sync          │        │
│     │ ...                          │     │                              │     └────────────────────────┘        │
│     └───────────────┬──────────────┘     └──────────────────────────────┘                                       │
│                     │                                     ^                                                     │
│                     │ secrets                             │ symlink targets                                     │
│                     v                                     │                                                     │
│     ┌──────────────────────────────┐       ┌──────────────────────────────┐                                     │
│     │ macOS Keychain               │       │ iCloud Drive                 │                                     │
│     │ (source of truth)            │  <->  │ SSH, GPG,                    │                                     │
│     │                              │       │ kube, tokens                 │                                     │
│     └──────────────────────────────┘       └──────────────────────────────┘                                     │
│                                                                                                                 │
└─────────────────────────────────────────────────────────────────────────────────────────────────────────────────┘
```

## 🌳 Source Directory Layout

```text
Dotfiles/
│
│   # chezmoi configuration
│
├── .chezmoi.toml.tmpl                                       # User config (iCloud config.toml or prompts)
├── .chezmoidata.toml                                        # Shared non-secret defaults
├── .chezmoidata/
│   ├── skills.toml                                          # Agent Skills inventory (name, source, licensing, watched owners)
│   ├── skills-owners.toml                                   # Skills of the watched owners (written by skills:sync)
│   └── zed.toml                                             # Installed Zed extensions (written by zed:dump)
├── .chezmoiignore                                           # Files excluded from $HOME
├── .chezmoitemplates/
│   ├── keychain                                             # Keychain lookup (list "<id>" "<account>" <keychain> <field>)
│   ├── keychain-flag                                        # The `security` flag that matches the lookup field
│   └── shell-helpers                                        # Reusable bash helpers for run scripts
│
│   # Run scripts (run by chezmoi apply, numbered for ordering)
│
├── .chezmoiscripts/
│   ├── run_before_00-check-*                                # Stop the apply on a copy of this repository nested inside it (every apply)
│   ├── run_before_00-unlock-*                               # Unlock dotfiles keychain (every apply)
│   ├── run_once_before_01-*                                 # Install Homebrew
│   ├── run_once_before_02-*                                 # Import keychain tokens from iCloud
│   ├── run_onchange_after_03-*                              # Install Homebrew packages (re-runs on Brewfile change)
│   ├── run_onchange_after_04-*                              # Fix iCloud symlink permissions (re-runs on config change)
│   ├── run_onchange_after_06-*                              # Install language runtimes and global CLI packages (re-runs on list change)
│   ├── run_once_after_07-*                                  # Fix zsh completion permissions
│   ├── run_after_08-*                                       # Export keychain to iCloud (every apply)
│   ├── run_after_09-*                                       # Install /etc/hosts from ~/.config/hosts (every apply, self-healing)
│   ├── run_after_10-*                                       # Clone and link the Agent Skills, fetch licensed ones, prune
│   ├── run_after_11-*                                       # Install the Hunspell dictionaries (every apply, self-healing)
│   ├── run_onchange_after_12-*                              # Load the runaway watcher LaunchAgent (re-runs on agent change)
│   └── run_onchange_after_13-*                              # Build, sign and load the display handover agent (re-runs on source, agent or config change)
│
│   # iCloud Drive symlinks (point $HOME directories at iCloud)
│
├── symlink_dot_ssh.tmpl                                     # ~/.ssh → iCloud
├── private_dot_gnupg/                                       # ~/.gnupg/* → iCloud (6 symlinks)
│   ├── symlink_common.conf.tmpl
│   ├── symlink_trustdb.gpg.tmpl
│   ├── symlink_sshcontrol.tmpl
│   ├── symlink_private-keys-v1.d.tmpl
│   ├── symlink_public-keys.d.tmpl
│   └── symlink_openpgp-revocs.d.tmpl
├── private_dot_kube/                                        # ~/.kube/config → iCloud
│   └── symlink_config.tmpl
│
│   # Shell configuration (sourced on every terminal open)
│
├── dot_zshenv                                               # PATH for non-interactive shells (mise shims, locale)
├── dot_zprofile                                             # Restores the mise shims after macOS path_helper (login shells)
├── dot_zshrc                                                # Shell orchestrator
├── private_dot_exports.tmpl                                 # Env vars, history, zsh options (0600, reads the keychain)
├── dot_functions                                            # Shell functions
├── dot_aliases                                              # Command aliases
├── dot_plugins                                              # Oh My Zsh plugin list, compiled by antidote
├── dot_completions                                          # zsh completions and plugins
│
│   # Tool configuration
│
├── dot_gitconfig.tmpl                                       # Git user, GPG signing, LFS, pull strategy
├── dot_gitignore_global                                     # Global gitignore (referenced by dot_gitconfig.tmpl)
├── private_dot_npmrc.tmpl                                   # npm registry tokens (0600, from keychain)
├── private_dot_wakatime.cfg.tmpl                            # WakaTime API key (0600, from keychain)
├── private_dot_atuin/config.toml.tmpl                       # Atuin history filter, built from history_ignore
├── dot_local/private_share/.keep                            # Keeps ~/.local/share at 0700, which holds the Agent Skills clones
├── dot_local/bin/executable_runaway-watch                   # Flags stuck processes and a busy GPU, run by launchd every 2 min
├── dot_local/bin/executable_claude-account-browser          # Opens a URL in the Chrome profile of a Claude Code account
├── dot_config/
│   ├── hosts                                                # /etc/hosts source
│   ├── mise/config.toml                                     # Language runtimes + global CLI packages
│   ├── runaway-watch/ignore                                 # Heavy work the runaway watcher never flags as busy
│   └── zed/private_settings.json.tmpl                       # Zed editor + MCP server keys (0600, from keychain)
├── private_dot_claude/                                      # ~/.claude/ (0700)
│   ├── private_CLAUDE.md                                    # Global Claude Code instructions (all projects)
│   ├── private_settings.json.tmpl                           # Claude Code user settings (plugins, marketplaces, permissions, hooks)
│   ├── private_hooks/                                       # ~/.claude/hooks/ (0700)
│   │   ├── private_executable_block-git-push.sh             # PreToolUse guard, blocks unrequested git push
│   │   ├── private_executable_block-git-destructive.sh      # PreToolUse guard, blocks git commands that discard work
│   │   ├── private_executable_check-commit-message.sh       # PreToolUse guard, validates the commit message
│   │   ├── private_executable_block-path-access.sh.tmpl     # PreToolUse guard, blocks configured paths on every tool
│   │   ├── private_executable_guard-live-sessions.sh        # Session guard, keeps two processes off one conversation
│   │   ├── private_executable_lock-memory-writes.sh         # Tool guard, makes concurrent memory writes exclusive
│   │   ├── private_executable_scan-written-secrets.sh       # PostToolUse guard, sonar secrets scan of written files
│   │   ├── private_executable_warn-denied-tools.sh          # SessionStart notice, project settings that withdraw core tools
│   │   └── private_executable_allow-bypass-rm.zsh           # PermissionRequest hook, approves non-critical rm prompts in bypass mode
│   └── private_plugins/                                     # ~/.claude/plugins/ (0700)
│       ├── create_installed_plugins.json.tmpl               # Claude Code plugin install state
│       └── create_known_marketplaces.json.tmpl              # Claude Code marketplace registry
│
│   # IDE settings
│
├── private_Library/Application Support/Code/User/
│   ├── settings.json.tmpl                                   # VS Code settings (home dir templated for Java/Gradle paths)
│   └── keybindings.json                                     # VS Code keybindings
├── private_Library/Application Support/display-handover-agent/
│   └── private_config.json.tmpl                             # Display handover agent config (0600), rendered from the copy on iCloud Drive
├── private_Library/LaunchAgents/
│   ├── com.jonathan-russ.display-handover-agent.plist.tmpl  # Keeps the display handover agent running (home dir templated)
│   └── com.jonathan-russ.runaway-watch.plist.tmpl           # Runs runaway-watch every 2 min (home dir templated)
│
│   # Tests (not copied to $HOME)
│
├── tests/claude-accounts.zsh                                # Regression tests for the claude:* functions, with stubs
├── tests/shell-startup.zsh                                  # Startup regression tests: keys, history filter, PATH, hooks
│
│   # Tools built by a run script (not copied to $HOME)
│
├── tools/display-handover-agent/                            # Swift package of the display handover agent, with its tests
│
│   # Package list (read by a run script, not copied to $HOME)
│
└── Brewfile                                                 # Homebrew packages
```

## 🔑 Key Concepts

### Symlink Mode

chezmoi runs with `mode = "symlink"`, so plain managed files in `$HOME` are symlinks into the chezmoi source directory rather than independent copies. chezmoi writes anything it cannot symlink as a real **copy**: templates (`.tmpl` files have to be rendered first) and files with a restrictive mode (the `private_` / `0600` attribute). For a file to become a true symlink it must be plain, with no `.tmpl` suffix and no `private_` or `executable_` prefix. A parent `private_dot_*/` directory still keeps the folder itself at `0700`.

> [!TIP]
> Symlinked `$HOME` files point at the source directory, so you can edit them in place. Editing `~/.zshrc` and editing the source file are the same write, which makes `chezmoi edit` optional. Templates, `private_` files and `executable_` files are the exception (e.g. `~/.claude/settings.json`, `~/.claude/CLAUDE.md` or `~/.local/bin/runaway-watch`). chezmoi writes them as copies, so when a tool such as Claude Code rewrites the target, nothing reaches the source. Run `chezmoi add` to capture those changes, or `chezmoi apply` to restore the tracked version.

For sensitive directories (SSH, GPG, kube), `symlink_*` templates point `$HOME` at **iCloud Drive**. This makes iCloud the single source of truth:

```text
$HOME                                    iCloud Drive (.dotfiles/)
─────────────────────────────────        ─────────────────────────────────────
~/.ssh/                             →    .ssh/
~/.gnupg/common.conf                →    .gnupg/common.conf
~/.gnupg/trustdb.gpg                →    .gnupg/trustdb.gpg
~/.gnupg/sshcontrol                 →    .gnupg/sshcontrol
~/.gnupg/private-keys-v1.d/         →    .gnupg/private-keys-v1.d/
~/.gnupg/public-keys.d/             →    .gnupg/public-keys.d/
~/.gnupg/openpgp-revocs.d/          →    .gnupg/openpgp-revocs.d/
~/.kube/config                      →    .kube/config
```

The `run_onchange_after_04-fix-icloud-permissions` script fixes the permissions on the symlink targets, broadly `0700` for directories and `0600` for private material, with SSH public keys and client config left readable at `0644`. It re-runs whenever the iCloud path or the names and modes of the files under the secrets directory change.

### File Naming Convention

chezmoi maps source filenames to target paths by replacing prefixes and stripping suffixes:

| Source                                           | Target                              | Notes                                                                           |
| ------------------------------------------------ | ----------------------------------- | ------------------------------------------------------------------------------- |
| `dot_zshrc`                                      | `~/.zshrc`                          | `dot_` becomes `.`, symlinked                                                   |
| `private_dot_exports.tmpl`                       | `~/.exports`                        | Rendered copy at `0600`, because it inlines keychain secrets                    |
| `private_dot_claude/private_settings.json.tmpl`  | `~/.claude/settings.json`           | Rendered copy, because both `.tmpl` and `private_` rule out a symlink           |
| `private_dot_claude/private_plugins/*.json.tmpl` | `~/.claude/plugins/*.json`          | Claude Code runtime state, `create_` seeds each file once and never rewrites it |
| `private_dot_claude/private_hooks/*`             | `~/.claude/hooks/*`                 | Copies at `0700`, rendered where a `.tmpl` suffix bakes in chezmoi data         |
| `private_dot_claude/private_CLAUDE.md`           | `~/.claude/CLAUDE.md`               | Plain copy, and `private_` keeps the source name out of the global gitignore    |
| `symlink_dot_ssh.tmpl`                           | `~/.ssh`                            | Symlink to the rendered iCloud path                                             |
| `private_dot_gnupg/`                             | `~/.gnupg/`                         | `private_` sets the directory to `0700`                                         |
| `private_Library/Application Support/...`        | `~/Library/Application Support/...` | `private_` keeps `~/Library` at `0700`                                          |

### Data Layers

chezmoi merges template data from multiple sources (later layers override earlier ones):

```text
┌─────────────────────────────────────────────────────────────────────────────────────┐
│                                                                                     │
│  Layer 3 (highest priority)                                                         │
│  chezmoi.toml [data]                                                                │
│                                                                                     │
│    email, name, gpg_key, icloud_secrets, ...                                        │
│                                                                                     │
├─────────────────────────────────────────────────────────────────────────────────────┤
│                                                                                     │
│  Layer 2                                                                            │
│  .chezmoidata.toml and .chezmoidata/                                                │
│                                                                                     │
│    editor, history_size, autostart_ssh_agent, default_hostname,                     │
│    tree_ignore, dock_apps, keychain_name, zed_extensions,                           │
│    claude_blocked_paths, ...                                                        │
│                                                                                     │
├─────────────────────────────────────────────────────────────────────────────────────┤
│                                                                                     │
│  Layer 1 (lowest priority)                                                          │
│  Built-in variables                                                                 │
│                                                                                     │
│    .chezmoi.os, .chezmoi.homeDir, .chezmoi.hostname, ...                            │
│                                                                                     │
└─────────────────────────────────────────────────────────────────────────────────────┘
  ↑ later layers override earlier ones
```

Layer 3 values come from two sources, resolved at `chezmoi init` time:

1. **iCloud `config.toml`**: chezmoi reads the Git email, name, and signing key from the top level of `~/Documents/General/Developer/.dotfiles/config.toml`. The file syncs through iCloud and stays outside the repo, so these values are never committed.
2. **Interactive prompts (fallback)**: If `config.toml` is not found or is missing a key, chezmoi uses `promptStringOnce`, which asks once and caches the answer.

Both `dot_*` templates and the run scripts in `.chezmoiscripts/` can read all three layers.

### chezmoi Configuration

The `.chezmoi.toml.tmpl` file also configures chezmoi behavior beyond template data:

| Section            | Purpose                                                                                                   |
| ------------------ | --------------------------------------------------------------------------------------------------------- |
| `mode = "symlink"` | Files in `$HOME` are symlinks to the source directory, not copies                                         |
| `[scriptEnv]`      | Sets `HOMEBREW_NO_AUTO_UPDATE=1`, `HOMEBREW_NO_INSTALL_CLEANUP=1`, `NONINTERACTIVE=1` for all run scripts |
| `[[textconv]]`     | Pipes `**/*.json` through `jq .` for readable `chezmoi diff` output, except Zed's JSONC settings          |

### Secrets Management

iCloud Drive stores two categories of data: **secrets** (keychain backup) and **non-secret config** (`config.toml`).

Secrets live in a dedicated `dotfiles` keychain (`~/Library/Keychains/dotfiles.keychain-db`), kept apart from the user's `login` keychain so managed entries do not mix with Wi-Fi, Safari, and AirDrop items. The dotfiles keychain locks on system sleep with no idle timeout (`security set-keychain-settings -l`). The [`run_before_00-unlock-keychain`](.chezmoiscripts/run_before_00-unlock-keychain.sh.tmpl) script unlocks it once at the start of every `chezmoi apply`, so every secret-reading template renders in a single pass without per-call prompts. Templates read entries at apply time through the `keychain` template helper.

> [!IMPORTANT]
> The dotfiles keychain is the source of truth. The iCloud tokens file is a backup, imported on a fresh machine by [`02-import-keychain`](.chezmoiscripts/run_once_before_02-import-keychain.sh.tmpl) and rewritten from the keychain by [`08-export-keychain`](.chezmoiscripts/run_after_08-export-keychain.sh.tmpl) after any apply where the two drift apart. Always use `secret:set` to add a secret, `secret:rename` to change its name or metadata, and `secret:remove` followed by `secret:set` to rotate a value. Never edit the iCloud tokens file directly.

```text
┌───────────────────────────────────────────────────────────┐
│ iCloud Drive                                              │
│ tokens file (backup)                                      │
│                                                           │
└────────────────────────────┬──────────────────────────────┘
                             │
                             │  script 02 (import on fresh mac)
                             v
┌───────────────────────────────────────────────────────────┐
│ macOS dotfiles keychain                                   │
│ (source of truth, separate from login keychain)           │
│                                                           │
└────────────────────────────┬──────────────────────────────┘
                             │
                             │  chezmoi apply (keychain helper reads at apply time)
                             v
┌───────────────────────────────────────────────────────────┐
│ Rendered files                                            │
│                                                           │
│   ~/.npmrc              ~/.exports                        │
│   ~/.wakatime.cfg       ~/.config/zed/settings.json       │
│                                                           │
└────────────────────────────┬──────────────────────────────┘
                             │
                             │  script 08: secrets:export (auto, every apply, reads the keychain)
                             v
┌───────────────────────────────────────────────────────────┐
│ iCloud Drive (backup updated)                             │
└───────────────────────────────────────────────────────────┘
```

**How it works:**

1. **The dotfiles keychain is the source of truth for secrets.** Templates read secrets with `includeTemplate "keychain" (list "<id>" "<account>" .keychain_name .keychain_lookup_field)`, which wraps `security find-generic-password` against the configured keychain and falls back to an empty string when the item is missing.
2. **The keychain is unlocked once per apply.** Script `00` (`run_before_00-unlock-keychain`) runs before chezmoi renders any template, calls `security unlock-keychain` with the cached password, and re-applies the lock policy (`-l` only), so the keychain stays open for the rest of the apply. That is what keeps secret-reading templates prompt-free.
3. **iCloud Drive is the backup.** Script `02` creates the dotfiles keychain on a fresh machine and imports tokens from iCloud into it. Script `08` runs after every apply and rewrites the tokens file when the keychain and the file differ.
4. **Shell functions** in `dot_functions` cover the full lifecycle. The `secret:` functions operate on a single entry, the `secrets:` functions on the whole set:
   - `secret:set <id> <account> <where> <kind> [comment]` to add a new entry (prompts for password)
   - `secret:get <id> <account>`, `secret:copy <id> <account>` to read (stdout / clipboard with auto-clear)
   - `secret:rename <old_id> <old_account> <new_id> <new_account> [new_where] [new_kind] [new_comment]` to move or update atomically
   - `secret:remove <id> <account>` to delete (and re-sync iCloud)
   - `secrets:list` for the sorted ID / Account / Kind / Used by / Where table (enumerates the keychain)
   - `secrets:import` to pull tokens-file entries missing from the keychain and report drift
   - `secrets:export` to rebuild the tokens file from the keychain (auto-runs via script `08`)

> [!NOTE]
> **Why a custom `keychain` template instead of chezmoi's built-in `keyring`?**
> The `keyring` function panics when a key is missing. The `keychain` helper returns an empty string when the item is missing (exit 44) and fails the render on any other error, such as a locked keychain. Templates then leave the setting out or render it empty.

**Naming convention.** Each managed entry uses five native Keychain Access fields:

- **Where** (`-s` / Service): the URL of the provider, stored in the keychain only (never in committed templates). macOS enforces `(Service, Account)` uniqueness at the storage layer.
- **Account** (`-a`): the identity at that provider.
- **Name** (`-l` / Label): the friendly identifier passed as `<id>` to every `secret:*` function and to `includeTemplate "keychain"`. By default it is also the **lookup key** templates use (configurable, see below).
- **Kind** (`-D` / `desc` attribute): the secret type, in Apple-style title case.
- **Comments** (`-j` / `icmt` attribute): the consumer (what reads this secret).

`_secrets:install` creates every entry with the `-A` flag, so chezmoi templates can read them at apply time without per-app keychain confirmation prompts.

The iCloud tokens file mirrors all five fields plus the password as tab-separated columns: `id<TAB>account<TAB>where<TAB>kind<TAB>comment<TAB>password`. Tabs rather than colons, because Where values contain `://`.

**Keychain configuration** (`.chezmoidata.toml`, defaults shown):

```toml
keychain_name         = "dotfiles"  # ~/Library/Keychains/<name>.keychain-db
keychain_lookup_field = "name"      # name | where | kind | comment
```

The `keychain_lookup_field` value selects the `security` flag templates match on (`name` → `-l`, `where` → `-s`, `kind` → `-D`, `comment` → `-j`). Only `name` works with the current call sites, because `_secrets:install` always writes the `<id>` into the Label. Keeping that default also keeps URLs out of committed `.tmpl` files.

chezmoi prompts for the **master password** once during `chezmoi init` (`promptStringOnce`) and caches it in the machine-local `~/.config/chezmoi/chezmoi.toml`. Leaving it empty (the default) ties the keychain to the login session's unlock state, so it feels like `login.keychain` in daily use, though `run_before_00` still has to unlock it for each apply. Setting a value creates a keychain that is locked by default and needs an explicit unlock in each session.

**Templates that read secrets:**

| Template                                            | What it reads                           |
| --------------------------------------------------- | --------------------------------------- |
| `private_dot_npmrc.tmpl`                            | npm registry token                      |
| `private_dot_npmrc.tmpl`                            | GitHub Packages token                   |
| `private_dot_exports.tmpl`                          | Infisical machine identity credentials  |
| `private_dot_wakatime.cfg.tmpl`                     | WakaTime API key                        |
| `dot_config/zed/private_settings.json.tmpl`         | Zed editor MCP server tokens (multiple) |
| `.chezmoiscripts/run_after_10-agent-skills.sh.tmpl` | HeroUI Pro license token                |

For the live values (ID / Account / Kind / Used by / Where), run `secrets:list`.

### Agent Skills

[Agent Skills](https://agentskills.io/specification) are `SKILL.md` directories that AI coding agents load as on-demand instructions. [`.chezmoidata/skills.toml`](.chezmoidata/skills.toml) is the inventory: it names every skill this machine should have and where each one comes from, and the people in `agent_skill_owners` contribute their catalogues through the generated [`.chezmoidata/skills-owners.toml`](.chezmoidata/skills-owners.toml). Nothing else decides. Add an entry and the next apply installs it, delete an entry and the next apply removes it.

Every skill ends up in `~/.agents/skills`, the ecosystem's convention for a personal skill directory, and Codex, Copilot CLI and Gemini CLI read it from there with no configuration at all. Claude Code reads only `~/.claude/skills`, so it gets a symlink per skill, which is the mechanism [its own documentation](https://code.claude.com/docs/en/skills) describes.

```text
.chezmoidata/skills.toml  +  skills-owners.toml    the inventory (400+ skills)
        │
        v
run_after_10-agent-skills, on every chezmoi apply
        ├──> one sparse git clone per repository ──> ~/.local/share/agent-skills/<owner>/<repo>
        │                                                     │ symlink per skill
        ├──> private clones, licensed downloads ──────> ~/.agents/skills/<name>
        │                                                     ├──> Codex, Copilot, Gemini read it natively
        └──> links ─────────────────────────────────────────> ~/.claude/skills/<name>
```

**Four source kinds**, one per entry, and the entry's keys say which:

| Keys                     | Installed as                         | Used for                                                         |
| ------------------------ | ------------------------------------ | ---------------------------------------------------------------- |
| `repo` (+ `path`, `ref`) | Sparse clone in the store, symlinked | A public GitHub repository, or one directory inside a larger one |
| `git`                    | Full clone in `~/.agents/skills`     | A private repository, cloned over SSH and edited in place        |
| `url` + `token`          | Download with a keychain token       | A licensed tarball                                               |
| none                     | Plain source files                   | A skill this repository owns, in `dot_agents/skills/<name>/`     |

**Clones.** [`run_after_10-agent-skills`](.chezmoiscripts/run_after_10-agent-skills.sh.tmpl) keeps one clone per source repository under `~/.local/share/agent-skills/<owner>/<repo>`, made with `--depth 1 --filter=blob:none --sparse` and narrowed with `git sparse-checkout set --no-cone` to the folders the inventory declares from it, so git fetches only those files. A repository whose skill is its root stays a full checkout. The script clones a missing repository on the spot, updates one not fetched for `agent_skills_refresh_days` with a shallow fetch and a reset, up to eight at a time, and calls git to narrow a clone only when its folders changed. With nothing due, a run makes no network call except the licensed downloads. `AGENT_SKILLS_REFRESH=1 chezmoi apply` updates every clone at once. The clones are mirrors, so an edit made inside one is lost at the next update.

**A private repository** (`git`) is a full clone straight into `~/.agents/skills`, because it is a working tree edited and pushed from there. It is only ever fast-forwarded. A pull that would need a merge commit or overwrite uncommitted changes fails with a warning and leaves the tree as it was, since the alternatives are inventing a merge or discarding the work. Commit and push, or delete the directory and let the next apply clone it again.

**Licensed skills** carry `token` and `account`, which name a keychain entry. The script reads the token at run time and hands it to `curl` on stdin in the request header, because a rendered token would show in every `chezmoi diff` and an argument is readable in the process table by any local account. The license never enters the repository.

**Failures stay contained and stay visible.** A repository that is deleted, renamed or unreachable fails its own clone or update, the script prints git's reason as a warning, and every other skill still installs. The script then checks every declared skill for a `SKILL.md` and names each one that has none, together with the source the inventory claims for it, on every apply until it is fixed:

```text
Error:   Failed to install the some-skill skill from someone/their-repo (skills/some-skill)
Info:    Fix or drop each entry above in .chezmoidata/skills.toml, or run skills:sync if it comes from a watched owner
```

**Owners.** Listing a name in `agent_skill_owners` and running [`skills:sync`](dot_functions) resolves that person's whole catalogue through the [skilld.dev](https://skilld.dev) registry into `.chezmoidata/skills-owners.toml`, which is generated and committed. Resolving owners at apply time instead would make every apply depend on the registry, and a registry that is slow or down would stop it, while the committed list lets the repository answer on its own which skills exist. A skill named by hand in `skills.toml` beats the registry's copy of the same name, which is how `slidev` stays on `slidevjs/slidev` rather than `antfu/skills`. Run `skills:sync` after naming one, because until the generated entry is gone chezmoi merges the two key by key. The sync also skips a name that an earlier owner already provides, and any name, repository or path outside a strict pattern, because each would otherwise reach a TOML key, a directory name or a shell script.

**Removal.** Dropping an entry leaves its link and clone behind, so the script keeps a ledger of what it installed at `~/.local/state/agent-skills/managed`, deletes what the inventory no longer names, and removes any clone no declared skill uses. Anything absent from that ledger is somebody else's and is left alone: a hand-installed skill in the shared directory, including one whose name the inventory also declares, a real directory inside an agent's skill directory, and a symlink pointing anywhere other than the shared directory all survive every apply. A dropped private clone is reported rather than deleted, since it may hold work that was never pushed.

**The listing has a budget.** At 400+ skills the names and descriptions come to about 150 KB, roughly 37,000 tokens. Claude Code and Gemini CLI list all of them, Codex caps its listing at the smaller of 2% of the context window and 8,000 characters and shortens or drops the rest, and every agent spends that text on every session. Trimming means removing entries here, or disabling per agent: `[[skills.config]]` with `enabled = false` in `~/.codex/config.toml`, `disabledSkills` in `~/.copilot/settings.json`, and `skillListingMaxDescChars` in Claude Code's settings.

> [!NOTE]
> `~/.agents/.skill-lock.json` is left over from `npx skills`, which installed this set before chezmoi did. It is inert, but running `npx skills update` would write over directories the script now owns. Declare skills in `.chezmoidata/skills.toml` instead. `npx skills find` is still the way to discover new ones.

### Claude Code Accounts

Extra accounts are optional. Plain `claude` stays the primary account in `~/.claude`, and only `claude:add` creates anything. An extra account is a directory under `~/.claude-accounts` that `claude:as` passes as `CLAUDE_CONFIG_DIR`, the mechanism [the authentication docs](https://code.claude.com/docs/en/authentication) name for staying signed in to several accounts. Claude Code then keeps `.claude.json` and the rest of what belongs to a login in that directory, and keys the keychain item on its path. Everything else links back to `~/.claude`, so every account has the same configuration and the same record of past work: any account can read the memory of a project and continue a session another account started.

```text
~/.claude/                     primary account, and everything the accounts share
├── settings.json  <────────┐
├── CLAUDE.md      <────────┤
├── commands/      <────────┤  one symlink per entry
├── projects/      <────────┤  transcripts and auto memory
├── history.jsonl  <────────┤  prompt history
├── skills/<name>  <────────┤
└── plugins/       <──┐     │
                      │     │
~/.claude-accounts/work/    │  CLAUDE_CONFIG_DIR of the account "work"
├── settings.json  ───┼─────┤
├── CLAUDE.md      ───┼─────┤
├── commands       ───┼─────┤
├── projects       ───┼─────┤
├── history.jsonl  ───┼─────┤
├── skills/<name>  ───┼─────┘
├── skills/synced/    │        claude.ai skills of this login
├── .claude.json      │        login metadata, trust, per-project state
└── plugins/synced/   │        sync state of this login, CLAUDE_CODE_PLUGIN_CACHE_DIR points up
```

| Component                                 | How an account gets it                                          | Reason                                                                                                                                                                                                                                                                            |
| ----------------------------------------- | --------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `settings.json`                           | Symlink, required before any launch                             | It registers the guard hooks. Claude Code writes through one symlink hop and keeps the link                                                                                                                                                                                       |
| `CLAUDE.md`, `commands`, and other config | Symlink for each entry that exists in `~/.claude`               | A real file or directory in the account stays, which is how an account keeps its own version                                                                                                                                                                                      |
| Skills                                    | One symlink per skill, refreshed at each launch                 | `skills/synced` holds the claude.ai skills of the signed-in account, so the directory itself stays per account                                                                                                                                                                    |
| Hooks                                     | Nothing needed                                                  | `settings.json` names them by absolute path                                                                                                                                                                                                                                       |
| Plugins                                   | `CLAUDE_CODE_PLUGIN_CACHE_DIR=~/.claude/plugins`                | One store with the same absolute paths for every account. `enabledPlugins` comes with `settings.json`, and `security` is a symlink because the security-guidance plugin keeps its venv there                                                                                      |
| User MCP servers                          | `--mcp-config=~/.claude.json` at launch                         | They live in `.claude.json`, which stays per account. The flag reads only `mcpServers`, so there is no copy to keep in sync                                                                                                                                                       |
| Login, MCP OAuth, plugin secrets          | Per account                                                     | One keychain item per config directory. `ANTHROPIC_CONFIG_DIR` moves Console logins, which `CLAUDE_CONFIG_DIR` does not cover                                                                                                                                                     |
| Memory, transcripts, prompt history       | Symlink for each entry, created in `~/.claude` first if missing | `projects`, `history.jsonl`, `agent-memory`, `memory`, `file-history`, `paste-cache`, `plans`, `session-env`, `tasks`, `teams`, `uploads` and `usage-data`. A real directory in the account gets a warning at every launch, because that account would work apart from the others |
| Trust, global config                      | Per account                                                     | They sit in `.claude.json` with the login metadata. Claude Code rewrites that file constantly, so it can be neither linked nor kept in sync from outside                                                                                                                          |
| Live processes, login caches              | Per account                                                     | `sessions`, `daemon`, `jobs`, `chrome`, `telemetry`, `cache` and `plugins/synced` belong to a running process or to the login                                                                                                                                                     |

Claude Code's cleanup deletes empty directories, which would leave a running session on a dangling link, so each shared state directory holds a `.keep` file. `image-cache` stays per account: cleanup wipes it, and transcripts embed the images anyway.

**Concurrency.** Sharing a directory is not the same as sharing it safely, and Claude Code 2.1.318 has no cross-process lock for any of this. Everything below comes from running the real binary with sessions forced to collide.

| Shared state               | What Claude Code does on its own                                                                            | What protects it                                                                                          |
| -------------------------- | ----------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------- |
| Memory, through `Edit`     | Reads, changes and rewrites with no lock. 42 of 157 edits reported success and were lost                    | `lock-memory-writes.sh` holds a lock from `PreToolUse` to `PostToolUse`. 0 of 720 lost                    |
| Memory, through `Write`    | Refuses if the session read the file and it changed since, but a `Write` with no earlier `Read` replaces it | The same hook refuses `Write` over a non-empty memory file, so `Edit` merges instead                      |
| Two new memories, one name | Every writer reports success and the last one wins                                                          | The same lock and refusal: exactly one wins and the other is told to use `Edit`                           |
| One live conversation      | Allows it. Both append and fork the transcript, and the next resume follows only the newest branch          | `claude:as` and plain `claude` add `--fork-session`, `guard-live-sessions.sh` covers `/resume` in-session |
| Separate conversations     | One file per session, so 24 parallel launches gave 24 valid transcripts                                     | Nothing needed                                                                                            |
| Prompt history             | Appends one line per prompt, and 3 identities typing at once kept all 24                                    | Nothing needed                                                                                            |
| Crash during a write       | Writes through a temp file and a rename, so 19,011 reads during writes saw no torn file                     | Nothing needed. A lock left by a dead session is taken over at once                                       |

Both hooks do nothing unless `~/.claude-accounts` exists, so one account alone keeps Claude Code's own behavior. All worktrees of a repository share one memory directory, while transcripts stay per worktree: `--continue` stays in its worktree, and `--resume <id>` or `Ctrl+W` in the picker reach the others. A running session sees a changed `MEMORY.md` on its next turn, and new topic files when it reads them.

Everything `claude:as` sets exists only in the environment of the launched process and its children. `claude:_run` starts the command from a subshell and unsets what a shell or parent session passes down that would replace the account's login or mark the launch as a child session, so a launch from inside another session runs as a session of its own on the account's own login. Launching an account therefore changes neither the calling shell nor the login of another account. It does not stop a running session from doing so, as the first limit below explains.

**Claude in Chrome.** Claude Code 2.1.318 reaches the browser only through the relay at `wss://bridge.claudeusercontent.com/chrome/<account UUID>`, and the extension joins the room of the account it is signed in to. Login, `deviceId` and the relay connection all belong to one Chrome profile, so one profile per account keeps the browsers apart, and a session on one account does not see a browser signed in to another.

- `claude:chrome <account>` opens the profile `Profile claude-<account>`, and Chrome creates it on first use. The extension connects only while its profile is loaded, so keep a window of it open.
- `claude:as` sets `BROWSER` to `claude-account-browser`, so `/login` and MCP sign-ins open in that profile. The default browser may hold another account's claude.ai session and would sign the account in as that one without saying so. `claude:accounts` warns when two accounts share an identity.
- Sessions on one account share its browser, and the extension gives each session its own tab group. Two signed-in profiles on one account count as two browsers, and `/chrome` picks between them. The choice is stored per account.
- The native messaging manifest exists once per browser, and every `--chrome` start rewrites it to point at its own config directory. That is harmless: the extension prefers the Claude Desktop host, and neither host carries Claude Code's tool calls.

**Limits.**

- This separates accounts, not users. Everything runs as one macOS user, so a process on one account can read the files and keychain item of another, or sign it out.
- Separation in Chrome rests on the shipped client code of Claude Code 2.1.318 and the extension, plus a stub relay. The real relay has not run with two signed-in accounts yet, so the first real setup should confirm that each account lists only its own browser.
- `settings.json` is one file for every account. `/model`, the first-run theme picker and most `/config` options write it, so a change from any account applies to all of them, and none of it reaches the template by itself. A few `/config` options stay in the account's `.claude.json`, and tips, reduced motion and output style write the project's `.claude/settings.local.json`.
- A plugin installed or updated from any account changes the store for all of them, and `plugins/data/<id>` and `plugins/store` are shared. Two installs at the same moment can lose a registry entry, as they can between two sessions on one account.
- Claude Code has no cross-process lock for `settings.json`, so two simultaneous writes keep only the last, also as on one account.
- `/resume` lists every session of a project, whichever account ran it, and resuming sends that transcript to the API under the current login.
- The memory lock covers Claude Code's file tools only. A Bash command or an editor writing to a memory file bypasses it. Appending with `>>` is still safe, a rewrite is not.
- A lock holder that stays alive but silent for 5 seconds loses the lock, which is what lets a call denied by another hook recover. A write held up longer than that, such as one waiting on a permission prompt, is no longer exclusive.
- `/resume` inside a running session cannot fork, so it warns and blocks the first prompt, and `/branch` continues in a copy. The block adds a line to the transcript. If the owner made a turn after that session opened and never writes again, the next resume follows the blocked branch, and the owner's last turns stay in the `.jsonl` file without appearing in the conversation.
- Starting Claude Code some other way than `claude:as` or `claude` in zsh skips the fork, so such a launch gets the same warning and block.
- Claude Code offers no way to refuse an edit to a source file another session changed in the same instant. Two sessions in one working tree can still overwrite each other, which is why a session starting there is told to use `--worktree`. `/rewind` restores files from the session's own checkpoints, also over what another session wrote since.
- Reading and writing through the links needs the alias's `--dangerously-skip-permissions`. In any other permission mode, Claude Code judges the link target as a sensitive file outside its own config directory and asks every time, or denies it with `-p` ([#98044](https://github.com/anthropics/claude-code/issues/98044)).
- Transcripts do not record the account. A session on an extra account states its account in its starting context, which stays in the transcript, and a session without that note ran on the primary.
- `cleanupPeriodDays` applies to the shared store from every account, so a cleanup started by any account deletes old sessions for all of them.
- `claude mcp list` shows only the account's own servers, because the shared ones arrive through the flag. `claude mcp add` from an account stays in that account.
- From a directory under `$HOME`, Claude Code also reads `~/.claude/CLAUDE.md` and `~/.claude/rules` as project files, so an account's own `CLAUDE.md` adds to the shared one there instead of replacing it.
- From `$HOME` itself Claude Code would also read `~/.claude/settings.json` as project settings and write a project row for every enabled plugin into the shared registry. Those rows outlast the session, so `claude:as` passes `--setting-sources=user,local` there. A session started in `$HOME` therefore reads no project source: `~/CLAUDE.md`, `~/.mcp.json` and the `CLAUDE.md` files, rules and skills of directories below it do not load, with no warning. `/fork` and `/tui` also refuse, blaming launch flags you did not type, while `/branch` still works. Starting in the project directory avoids all of this.
- Do not move or rename an account directory. The keychain item is keyed on the exact path, so the login would stay behind. `claude:remove` signs out first for the same reason.
- `/tmp/claude-<uid>`, `.mcp.json` and the rest of a project's `.claude/` stay shared between accounts by design. Each account accepts the trust dialog and project MCP servers once.
- Editor integrations run under the process that starts them, so Zed and VS Code stay on the primary account.

### Shell Loading Order

When a new terminal opens, startup runs in this exact order. zsh reads the first three files on its own, then `~/.zshrc` drives the rest:

```text
  ~/.zshenv ────────────── mise shims, locale (every zsh, including non-interactive)
          │
          v
  /etc/zprofile ────────── macOS path_helper rebuilds PATH (login shells only),
          │                demoting the shims that .zshenv prepended
          v
  ~/.zprofile ──────────── Restores the mise shims to the front of PATH
          │
          v
  ~/.exports ───────────── Env vars, history, zsh options
          │
          v
  ~/.functions ─────────── Utility functions (secrets, toolchain, Git, ...)
          │
          v
  PATH setup ───────────── Homebrew first, then tool paths, then mise activation
          │
          v
  plugins:load ─────────── Oh My Zsh bundle, compiled by antidote from ~/.plugins
          │
          v
  ~/.aliases ───────────── Command aliases (override the bundle where the two collide)
          │
          v
  ~/.completions ───────── zsh completions, autosuggestions, syntax highlighting
          │
          v
  Atuin, Figxit ────────── Atuin history recording, Figxit autocomplete popup
          │
          v
  Runtime hooks ────────── SSH agent, runaway watcher alerts
          │
          v
  Daily checks ─────────── mise tool upgrades, brew deprecation/outdated, plugin updates (once per 24h)
```

### Run Script Execution

Scripts in `.chezmoiscripts/` are numbered for deterministic ordering. The filename prefix determines when and how often they run:

| Prefix                | Behavior                            | Example                                                                                    |
| --------------------- | ----------------------------------- | ------------------------------------------------------------------------------------------ |
| `run_before_`         | Every `chezmoi apply`, before files | Stop on a nested copy of this repository, unlock dotfiles keychain                         |
| `run_once_before_`    | Once, before files are copied       | Install Homebrew, import keychain                                                          |
| `run_onchange_after_` | Re-runs when script content changes | Homebrew packages (Brewfile hash embedded in script)                                       |
| `run_once_after_`     | Once, after files are copied        | Fix zsh completion permissions                                                             |
| `run_after_`          | Every `chezmoi apply`, after files  | Export keychain to iCloud, install /etc/hosts and Hunspell dictionaries, link Agent Skills |

Every script includes `{{ template "shell-helpers" . }}`, which provides shared bash helpers:

| Helper                  | Purpose                                                |
| ----------------------- | ------------------------------------------------------ |
| `_log <level> <msg>`    | Colored logging (error, success, warning, info, debug) |
| `_cmd_exists <cmd>`     | Check whether a command exists in PATH                 |
| `_ensure_brew`          | Load Homebrew shellenv (Apple silicon and Intel)       |
| `_ensure_icloud <path>` | Trigger an iCloud Drive download for a path            |

## 🗺️ Entry Points

| What you want to do                  | Start here                                                                                         |
| ------------------------------------ | -------------------------------------------------------------------------------------------------- |
| Understand shell startup             | `dot_zshrc`                                                                                        |
| Add an environment variable          | `private_dot_exports.tmpl`                                                                         |
| Add a shell function                 | `dot_functions`                                                                                    |
| Add a command shortcut               | `dot_aliases`                                                                                      |
| Add or remove an Oh My Zsh plugin    | `dot_plugins` (the next shell rebuilds the compiled bundle)                                        |
| Force a plugin bundle rebuild        | `rm ~/.cache/zsh/plugins.zsh`                                                                      |
| Update the Oh My Zsh plugins         | `plugins:update` (runs once a day, alongside mise and brew)                                        |
| Load a plugin if its tool exists     | `conditional:have:<tool>` in `dot_plugins`, guard in `dot_functions`                               |
| See which aliases shadow a binary    | `alias:shadows`                                                                                    |
| Change a shared default              | `.chezmoidata.toml`                                                                                |
| Add a user-prompted value            | `.chezmoi.toml.tmpl`                                                                               |
| Preset the Git identity or GPG key   | `config.toml` on iCloud Drive                                                                      |
| Add a Homebrew package               | `Brewfile`                                                                                         |
| Refresh the Brewfile                 | `brew:dump` (adds `--no-npm`)                                                                      |
| Keep a formula out of the Brewfile   | `brew tab --no-installed-on-request <formula>`                                                     |
| Refresh the Zed extension list       | `zed:dump` (Zed has no CLI for this)                                                               |
| Add a runtime or global CLI package  | `dot_config/mise/config.toml`                                                                      |
| Edit global Claude Code instructions | `private_dot_claude/private_CLAUDE.md`                                                             |
| Change a Claude Code guard hook      | `private_dot_claude/private_hooks/`                                                                |
| Change the paths Claude cannot touch | `.chezmoidata.toml` (`claude_blocked_paths`)                                                       |
| Add a Claude Code account            | `claude:add <account>`, then `claude:as <account>`                                                 |
| List or remove Claude Code accounts  | `claude:accounts`, `claude:remove <account>`                                                       |
| Test the account functions           | `zsh -f tests/claude-accounts.zsh`                                                                 |
| Test the shell startup               | `zsh -f tests/shell-startup.zsh`                                                                   |
| Add or remove an Agent Skill         | `.chezmoidata/skills.toml`                                                                         |
| Follow everyone one person publishes | `.chezmoidata/skills.toml` (`agent_skill_owners`), then `skills:sync`                              |
| Find out why a skill is missing      | The `Failed to install the <name> skill` errors at the end of `chezmoi apply`                      |
| Update the Agent Skills now          | `AGENT_SKILLS_REFRESH=1 chezmoi apply` (any apply updates clones older than a week)                |
| Teach another agent about the skills | `.chezmoidata/skills.toml` (`agent_skills_link_dirs`), only if it cannot read `~/.agents/skills`   |
| Edit a repository-owned Agent Skill  | Its directory under `dot_agents/skills/`, which symlinks straight into `~/.agents/skills`          |
| Add a managed secret                 | `secret:set <id> <account> <where> <kind> [comment]` then `includeTemplate "keychain"`             |
| Rename or update a secret            | `secret:rename <old_id> <old_account> <new_id> <new_account> [new_where] [new_kind] [new_comment]` |
| Inspect or audit secrets             | `secrets:list` (table view), `secrets:import` (sync + drift), `secret:copy` (clipboard)            |
| Change keychain name or lookup field | `.chezmoidata.toml` (`keychain_name`, `keychain_lookup_field`)                                     |
| Set a master keychain password       | `chezmoi init --prompt` (forces every `prompt*Once` value to be asked again)                       |
| Manage `/etc/hosts` entries          | `dot_config/hosts`                                                                                 |
| Symlink a new directory to iCloud    | Create a `symlink_dot_<name>.tmpl` with the iCloud path                                            |
| Add a new setup step                 | Create a numbered `run_*` script in `.chezmoiscripts/`                                             |
| Modify shared script helpers         | `.chezmoitemplates/shell-helpers`                                                                  |
| Change the display handover agent    | `tools/display-handover-agent/`, then `chezmoi apply` (script 13 rebuilds and restarts it)         |
| Test the display handover agent      | `swift test --package-path tools/display-handover-agent`                                           |
| Pause the display handover agent     | `display-handover-agent status`, `pause [minutes]`, `resume`, `reconnect`                          |

## 💡 Design Decisions

| Decision                                                          | Rationale                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| ----------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Symlink mode**                                                  | Editing a symlinked `$HOME` file edits the source directly, so no `chezmoi edit` is needed. Templates, `private_` files and `executable_` files are the exception. chezmoi writes them as real copies, because rendered output and non-default modes cannot be expressed as a symlink.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| **iCloud symlinks for SSH/GPG/kube**                              | One copy of every key across all machines, with no copy scripts to maintain. chezmoi creates the symlinks and a `run_onchange_after` script fixes the permissions.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| **Dedicated dotfiles keychain over login keychain**               | Managed entries get their own sidebar entry in Keychain Access instead of mixing with Safari and Wi-Fi items. An empty unlock password ties the keychain to the login session, so it feels the same to use. Secrets never sit in plaintext in the repo, and FileVault covers rendered files at rest.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| **`-A` flag on every managed entry**                              | Lets any process running as the user read the entry with no confirmation prompt, which is what allows chezmoi templates to render unattended. The trade-off against the login keychain's per-app prompts is that malware running as the user can silently read these credentials. Acceptable for personal dev secrets behind FileVault, screen lock, and a strong Apple ID with 2FA.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| **Upfront unlock (`run_before_00`) over per-call prompts**        | The `securityd` daemon does not manage a custom keychain the way it manages `login.keychain`, so every `security find-generic-password` call against a locked keychain raises its own prompt. One `unlock-keychain` at the start of each apply turns ten-plus prompts into none. It also re-applies `set-keychain-settings -l` (lock on sleep, no idle timeout), so a misconfigured keychain on an existing machine repairs itself.                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| **Tokens file mode `0600`**                                       | Enforced by `_secrets:ensure-tokens-file` (an idempotent `chmod`). Defends against reads by other local users on a shared Mac, even though the file is also encrypted in iCloud and covered by FileVault at rest.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| **Configurable keychain via `.chezmoidata.toml`**                 | The `keychain_name` value lets a fork change the keychain filename without touching any template. `keychain_lookup_field` selects the `security` flag that lookups use, but only `name` (Label) works with the current call sites, because `_secrets:install` always writes the `<id>` into the Label. Keeping URLs out of committed `.tmpl` files is what `name` buys.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| **Action-first log convention**                                   | Every `log` / `_log` message starts with a verb (`Imported`, `Failed to update`, `Skipped`, `Installing…`) and keeps formatting colons out of the body, so the `<Level>:` prefix carries the only formatting colon. Colons inside data values, such as URLs or a function name like `secret:rename`, are fine. Failures can be found with a `^Error:` grep, and the level and the action both read in one line.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| **iCloud `config.toml` over init prompts**                        | A fresh Mac reads the Git identity and signing key from a TOML file on iCloud instead of asking for them, so every Mac gets the same values without committing them to the repo.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| **`keychain` template helper**                                    | Wraps `security find-generic-password` in a reusable one-liner. Returns an empty string for a missing key, whereas chezmoi's `keyring` panics.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| **Numbered run scripts**                                          | Deterministic ordering rules out race conditions (the keychain import in script 02 has to finish before any template reads a secret).                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              |
| **`run_once_` for setup, `run_onchange_` for content-driven**     | Embedded content hashes reinstall Homebrew packages and the mise tool list only when their source files change. Each script also embeds a presence marker for the tool it drives, so a run skipped because `brew` or `mise` was missing re-fires the day that tool arrives instead of recording the skip as final.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| **`scriptEnv` for Homebrew flags**                                | `HOMEBREW_NO_AUTO_UPDATE=1` stops Homebrew from auto-updating during scripted installs, which keeps apply fast and deterministic. `HOMEBREW_NO_INSTALL_CLEANUP=1` keeps `brew cleanup` off the install path for the same reason. `NONINTERACTIVE=1` is read by the Homebrew installer script in `run_once_before_01`, not by `brew` itself.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| **mise activated after the `PATH` setup**                         | mise resolves versions inside a compiled binary, not a sourced shell script, so there is no lazy-loading trick and no `cd` hook of our own to maintain. Ordering is the one hard rule. Activation runs after `brew shellenv` and every `path:add`, so startup code already finds the managed tools, and Homebrew's own `node`, a dependency of eslint, prettier, and vite, stays behind mise's. It runs before `plugins:load`, because plugins that regenerate completions in background jobs, codex's among them, would otherwise run those tools through the slower shims. That costs more CPU than the one extra `mise hook-env` the composer plugin's later `PATH` append causes at the first prompt.                                                                                                                                                                                          |
| **`.zprofile` restores the mise shims**                           | `.zshenv` puts the shims first, then macOS `/etc/zprofile` runs `path_helper -s`, which rebuilds `PATH` and appends the rest at the end. On a login shell the shims land behind `/opt/homebrew/bin`, so Homebrew's node wins. Interactive shells recover through `mise activate zsh`, but login shells that never read `.zshrc` do not, and those are the shells `.zshenv` exists to cover. Chosen over `setopt no_global_rcs`, which disables `/etc/zprofile` outright.                                                                                                                                                                                                                                                                                                                                                                                                                           |
| **No Kiro CLI shell integration**                                 | [Kiro CLI 3.0](https://kiro.dev/changelog/cli/3-0/) retired inline autocomplete along with the desktop app, and Homebrew's `kiro-cli` cask has been a standalone binary since 2026-10-31. It runs like any other CLI, so nothing in the shell or the editor terminals caters to it: no pre and post blocks and no `FIG_NEW_SESSION` or `Q_NEW_SESSION`. The blocks have to stay out of `.zprofile` and `.zshrc`, because the first chat on 3.0 rewrites any it finds through the symlinks into this repository and leaves a `~/.local/bin` PATH line in their place. The old desktop app also self-updated behind Homebrew's back and leaked a mounted DMG on every update.                                                                                                                                                                                                                        |
| **Every mise command pins itself to `$HOME`**                     | mise resolves `[tools]` from the working directory upward, and trust does not gate that: it asks for trust before running `[env]`, `[tasks]`, and `[hooks]`, never before reading a tool list. An unscoped `mise upgrade` from `run:daily` would therefore install the toolchain of whatever project the first terminal of the day opened in. `install`, `upgrade`, `prune`, `doctor`, and `cache path` all run with `-C "$HOME"`.                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| **`mise prune` after `mise install`**                             | `mise install` only adds. Dropping a tool from `config.toml` re-fires the script but leaves the old install and its shims in place, and `.zshenv` keeps that shim directory on `PATH` for every zsh. `prune` removes versions no tracked config still asks for, so project toolchains survive, and it rebuilds the shim directory in the same pass.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| **`mise doctor` closes the install script**                       | `mise install` reads an existing install directory as proof the tool is there, and the `incomplete` marker that would contradict it lives in mise's cache, where a manual `mise cache clear` or mise's age-based cache pruning can remove it. An apply interrupted while java downloaded can then leave an empty directory that every later run skips, no shim is generated, and `not_found_system_fallback = false` turns the call into a hard failure instead of a wrong answer. mise 2026.8.12 taught `doctor` to report that case. It runs at the moment the phantom would be cemented rather than on the daily stamp, so it costs no shell startup, and only real problems set a non-zero status, so the standing self-update warning this Homebrew install cannot act on never trips it.                                                                                                     |
| **Homebrew owns the mise binary**                                 | mise 2026.8.11 added an opt-in `auto_update` that replaces the running binary and re-execs the command. It stays unset. The Homebrew keg ships a `.disable-self-update` marker, so `mise doctor` reports `self_update_available: no` and the setting is skipped even when set. Writing it down would be dead configuration, not a policy. Ownership stays split by layer instead: the `brew autoupdate` LaunchAgent upgrades the binary daily, `brew:check` reports it when that lags, and `mise:update` covers only the managed tools. Revisit this the day mise stops arriving through Homebrew, because `auto_update` becomes live at that point.                                                                                                                                                                                                                                               |
| **antidote for Oh My Zsh plugins**                                | Plugins are listed in `dot_plugins` and compiled into one flat `~/.cache/zsh/plugins.zsh`. A normal startup sources that single file and does no plugin resolution, because antidote itself loads only when the list is newer than the compiled bundle. Same shape as `mise/config.toml`: a plain tracked file, symlinked rather than rendered, so editing `~/.plugins` edits the source and the next shell rebuilds. The compiled output lives under `~/.cache` because it is derived, which keeps `$HOME` to the one file you edit. Chosen over a full Oh My Zsh install, which brings a framework that sets its own options and prompt, and over a hand-rolled clone, which would mean owning the update logic. A `run_onchange_` script was considered and rejected, because it would only move the one-time build from the first shell to `chezmoi apply`, at the cost of a second code path. |
| **`plugins:update` on the daily stamp**                           | antidote clones a plugin once and never revisits it, so without this the Oh My Zsh checkout would stay at whatever commit it had on the day it was cloned. `run:daily plugins plugins:update` puts it on the same 24-hour stamp as `mise:update` and `brew:check`. It rebuilds the bundle in place rather than deleting it, so a failed rebuild leaves a working older bundle instead of a shell with no plugins. The Homebrew plugins in `.completions` are unaffected, because `brew upgrade` already covers those.                                                                                                                                                                                                                                                                                                                                                                              |
| **Completion cache enabled in `plugins:load`**                    | `zstyle ':completion:*' use-cache on`, with a `cache-path` under `ZSH_CACHE_DIR`. zsh ships this off, and several plugins call `_retrieve_cache` and `_store_cache` while they load. Without it the composer plugin re-runs `composer global config bin-dir` on every shell to find its vendor path, measured at 236 ms against 6 ms once the cache answers. It has to be set in `plugins:load` rather than `.completions`, because the plugins ask for it before `.completions` runs.                                                                                                                                                                                                                                                                                                                                                                                                             |
| **`plugins:load` is a function, not inline `.zshrc`**             | `.zshrc` is an orchestrator that calls named functions (`run:daily`, `ssh:agent`), so the plugin loader is one too. Sourcing the bundle inside a function was checked rather than assumed: aliases, functions, and `typeset -g` values all survive it, and the only value that stops reaching the shell is the git plugin's `git_version` scratch variable. It turns job control off while the bundle loads, so the eight plugins that regenerate completions in a `&                                                                                                                                                                                                                                                                                                                                                                                                                              | `job stay in the shell's foreground group and the terminal cannot stop them (see`run:daily`). |
| **`alias:shadows` over a longer correction list**                 | The bundle has no equivalent of `alias:safe`, so a plugin update can quietly claim a command name. Rather than trying to predict that once, `alias:shadows` prints the current answer, and the corrections list in `.aliases` records the decisions already taken. It is what caught the nestjs plugin claiming `ng` from the Angular CLI.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         |
| **Plugins load before `.aliases`**                                | The bundle claims over 800 names and `.aliases` declares about 135, of which roughly two dozen overlap. Loading plugins first makes `.aliases` the authority on its own names, so every override is a visible line in a tracked file rather than a silent win for whichever file loaded last. Seven names went to the plugins instead (`l`, `la`, `gba`, `gbd`, `gcl`, `glg`, `grep`) and were deleted from `.aliases` rather than redeclared, so no third-party alias text is copied into this repo.                                                                                                                                                                                                                                                                                                                                                                                              |
| **`alias:_taken` instead of `cmd:exists` in the alias guards**    | `cmd:exists` is `command -v`, which resolves aliases as well as binaries. With the bundle loading first, every plugin alias looked like an existing command, so `alias:safe` stepped aside for all of them. The guards now test `$commands`, `$functions` and `$builtins` only. Shadowing a real command is still refused and still warned about. Sitting on top of a plugin alias is the intended behavior.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| **Deferred `compdef` queue**                                      | The git, kubectl, npm, and gradle plugins call `compdef` as they load, but the completion system does not start until `.completions`, which finishes `fpath` first. `plugins:load` installs a stub that queues those calls, and `.completions` replays them. Running `compinit` early instead does not work, because a second `compinit` discards everything registered against the first.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         |
| **`conditional:have:<tool>` for plugins with no tool**            | `terraform`, `sbt`, `multipass`, `mongocli`, `pre-commit`, and `rails` are listed but wrapped in a guard, so each activates the day its tool is installed and costs a single test until then. `have:rails` is hand-written rather than generated, because macOS ships `/usr/bin/rails`, a stub that only prints "Rails is not currently installed", so a plain `cmd:exists` would load 73 aliases on a machine with no Rails.                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| **Conventional Commit aliases in `dot_gitconfig.tmpl`**           | The `git-commit` plugin creates them by running `git config --global`, which rewrites `~/.gitconfig` behind chezmoi's back and drifts from the source on every apply. The same twelve types live in the template instead, sharing one `cc` implementation so each alias only binds its type. Verified to behave identically to the plugin across a 16-case matrix.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| **compinit caching**                                              | compinit's own freshness check globs every completion file on `fpath`, 1216 of them across 47 directories, and costs about 440 ms per shell. `.completions` passes `-C` to skip it and decides staleness itself: it drops `~/.cache/zsh/compdump` when the dump is over 24 hours old, or when the recorded `fpath` list no longer matches. Directory mtimes would catch a new tool the same day but are useless here, because eight Oh My Zsh plugins rewrite `~/.cache/oh-my-zsh/completions` in the background on every shell. The age test is an array assignment rather than a `[[ ]]` conditional: `[[ ]]` never performs filename generation, so a glob qualifier inside one is just text and the test always passes.                                                                                                                                                                        |
| **bun's completion goes on `fpath`, never sourced**               | `~/.bun/_bun` is a `#compdef bun` file, but it ends in `if ! command -v compinit; then autoload -U compinit && compinit; fi`. Sourced before `.completions` has loaded `compinit`, that probe fails and bun runs a full uncached `compinit` (460 ms). Putting `~/.bun` on `fpath` gives the same completion through the cached dump, with no load order to get right.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              |
| **`run:daily` update gating**                                     | The `run:daily` wrapper puts `mise:update`, `brew:check`, and `plugins:update` behind a stamp file in `~/.cache/daily/`, with a `(N.mh-24^ms-0)` freshness check that costs zero forks and ignores a future-dated stamp. Keeps slow update commands off every shell startup. Each run starts in its own session with no terminal (perl `setsid`), so no prompt waits on it and its output waits for the next shell. A plain background job got stopped when it touched the tty, as antidote 2.3.0 does, and spun for days. A watchdog sends TERM and then KILL after `RUN_DAILY_TIMEOUT` seconds (300 by default). `mise:update` runs its upgrade at `MISE_LOG_LEVEL=warn`. Since mise 2026.9.2 a captured upgrade narrates version resolution one line per tool, so an ordinary day arrives as 40 lines of progress at the default level and 2 at `warn`.                                         |
| **A runaway watcher, not CPU alerts**                             | A stuck process holds one core, a tenth of this Mac, so overall CPU thresholds never fire for it. `runaway-watch` runs from launchd every two minutes, compares each process's CPU time with the last `ps` sample, and flags one averaging 80% of a core for 15 minutes, a process group suspended for 30, and GPU load at 80% for 15. A streak survives dips to half that rate, because a loaded machine starves even a spinning process, and a new run at full rate restarts a streak that averages less. It only notifies, and every new terminal repeats the list, because a Focus mode files the notification away silently. GPU time per process needs root, so that alert names the busiest CPU processes. CPU time is counted per PID, so a loop that keeps starting short-lived commands goes unflagged.                                                                                  |
| **A compiled display handover agent, not a script**               | `display-handover-agent` takes the main Dell monitor off the desktop during HDMI use. It has to run as a long-lived process that receives IOKit sleep and wake notifications. The Sync Box certificate has to be checked against its pinned CA, and the LibreSSL builds behind macOS `curl` and Python reject its date encoding. The Local Network privacy setting needs a stable signing identifier. So the agent is a Swift package in `tools/`, which script 13 builds into the chezmoi cache, signs ad hoc and installs at `~/.local/bin`. Its hardware IDs live on iCloud Drive, and chezmoi renders a local `0600` copy of `config.json`, because the privacy protection on `~/Documents` keeps a LaunchAgent from reading through a symlink. Its Sync Box token stays in the login keychain, which stays unlocked when the dotfiles keychain locks on sleep.                                |
| **`/etc/hosts` is a root-owned copy**                             | chezmoi links `~/.config/hosts` to `dot_config/hosts`. Script 09 installs that file over `/etc/hosts` as `root:wheel 0644`. It was a symlink into `$HOME` until it turned out to hand every process running as this user the ability to rewrite system name resolution with no sudo, which the system expects to be root-only. The script runs on every apply rather than behind a content hash, because the state it depends on is `/etc/hosts` itself, which a macOS upgrade or an installer can replace. `cmp` follows a symlink and would call the old layout identical, so a symlink is tested for separately, and the new file is written beside the target and renamed, because renaming over a symlink replaces the link rather than writing through it.                                                                                                                                   |
| **Global Claude instructions as `private_CLAUDE.md`**             | Claude Code loads `~/.claude/CLAUDE.md` at the start of every session in every project, before any repository `CLAUDE.md`, so the file carries only cross-project rules and lets repository conventions win. The `private_` prefix keeps the target file at `0600` like the rest of `~/.claude`, and it also keeps the source name clear of the global gitignore's `**/CLAUDE.md` rule, which would otherwise ignore the source file in this very repo. Like the settings template, the file is written as a copy, so edits made directly to the target need `chezmoi add` to reach the source.                                                                                                                                                                                                                                                                                                    |
| **A PreToolUse hook guards `git push`**                           | "Never push unless explicitly asked" needs mechanical enforcement, because CLAUDE.md instructions are advisory and the `claude` alias runs with `--dangerously-skip-permissions`, which skips `ask` permission rules. A `deny` rule would block requested pushes too. The settings filter narrows the hook to git commands as a fast path, and the script itself inspects the actual command, blocks any `git push` invocation (including flagged forms such as `git -C <path> push`) with exit code 2, and tells Claude to re-run the command with `CLAUDE_PUSH_OK=1` once the user has explicitly asked for the push. The `private_executable_` prefix renders the script at `0700`.                                                                                                                                                                                                             |
| **Write-time secrets scan and destructive git guard**             | The SonarQube integration only scans files Claude reads and user prompts, so a PostToolUse hook runs `sonar analyze secrets` on every file Claude writes and feeds findings back with exit code 2. A second PreToolUse guard blocks `git reset --hard`, forced `git clean`, forced `git checkout`, and worktree-discarding `checkout` and `restore` behind the same explicit-confirmation pattern as the push guard (`CLAUDE_DESTRUCTIVE_OK=1`). The sonar-installed wrappers under `~/.claude/hooks/sonar-secrets/` stay vendor-managed and out of chezmoi, while their settings registration is templated so `chezmoi apply` cannot wipe it.                                                                                                                                                                                                                                                     |
| **Commit style enforced by an agent hook, not a git hook**        | A global `core.hooksPath` was tried and reverted: it hijacks every repo's hook path (git-lfs and local tooling install into `.git/hooks`) and binds the human too, while the rule only needs to steer the agent. A PreToolUse hook now validates the Conventional Commits subject (lowercase type) and rejects Claude attribution trailers in commands it can parse, fails open for editor-based commits and exotic quoting, and accepts `CLAUDE_COMMIT_OK=1` when a repository's documented convention intentionally differs. Bodies and footers stay unrestricted.                                                                                                                                                                                                                                                                                                                               |
| **A path blocklist needs a hook, not just a deny rule**           | One list in `.chezmoidata.toml` (`claude_blocked_paths`) feeds both `permissions.deny` and a PreToolUse guard, since neither alone suffices. Deny rules reach the `@` mentions no hook sees, but validate paths for only about thirty six recognised commands: before this machine's managed policy landed, a deny rule blocked `cat file` while `python3 -c` read it. That policy (`allowManagedPermissionRulesOnly`) drops every non-managed rule, so here the hook is the only enforcement. It registers for every tool, since Monitor, PowerShell and Tmux also run commands, and matches path text rather than command names, since zsh reads through hundreds of aliases and a bare `< file`. Most entries are bare names, so a directory stays covered through a symlink or copy. No override: this is a confidentiality boundary. A project's `disableAllHooks` still defeats it.          |
| **A declared inventory over a skills package manager**            | `npx skills` installed this set first, and its lockfile lives in `~/.agents`, outside the repository, so the repository never held the answer to which skills exist. Declaring every skill in `.chezmoidata/skills.toml` puts that answer in the repository, updates on `chezmoi update` like everything else, and needs no second package manager on a fresh machine.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| **One shared skills directory over a copy per agent**             | `~/.agents/skills` is the ecosystem's shared personal location, and Codex, Copilot CLI and Gemini CLI each read it with no configuration. Only Claude Code needs anything, and one symlink per skill is what its documentation describes. Linking into the others as well was tried and rejected: they would list every skill twice against a skills budget capped at a fraction of the context window.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| **Per-skill symlinks over symlinking the whole directory**        | Claude Code does follow a symlinked `~/.claude/skills`, measured on 2.1.269, but that hands the entire directory to this repository. Codex shows why that is wrong: it keeps its own bundled skills in `~/.codex/skills/.system`. A link per skill leaves every agent's directory theirs.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| **A ledger over pruning whatever is undeclared**                  | Dropping an entry leaves its link and clone behind, so removal needs a sweep. Sweeping everything undeclared would also delete a skill installed by hand, which is the one thing the sweep must not do. `run_after_10` records what it installed, never a name another installer occupies, and deletes only what it stops declaring. The clone store is the exception: nothing but this script writes there.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| **Licensed skills download on every apply**                       | The HeroUI CDN sends `no-store` and no `ETag`, so a conditional request is not possible and a stamp file would be the only way to skip one. The two tarballs are 13 KB together, and the script replaces a skill only when the bytes differ, so an unchanged apply costs one request and prints nothing. Being offline warns and keeps the installed copy.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         |
| **Plugins that duplicate declared skills disabled**               | `frontend-design`, `mattpocock-skills` and `skill-creator` ship skills the inventory already declares for every agent. Two copies of a skill both reach the model, and the plugin's copy is pinned to whatever the marketplace last published rather than tracking upstream. The reverse holds for `plugin-dev` and `hookify`: their skills only matter in Claude Code, so the plugin keeps them and the inventory does not declare them.                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| **One sparse clone per repository, not an archive per skill**     | chezmoi unpacks every `archive` external again on each command that computes the target state, so one archive per skill made `apply`, `diff`, `status` and `edit` take about 40 seconds at 400 skills, and each tarball carried a whole repository for one folder. A shallow, blobless, sparse clone per repository fetches only the declared folders (5 MB instead of 126 MB for HyperFrames), and chezmoi commands take well under a second.                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| **The run script owns the clones, not chezmoi externals**         | chezmoi stops a whole apply at the first external that fails, and only the `--keep-going` flag changes that. As externals, one deleted upstream repository, a force-push or a week offline would keep `.zshrc` and everything after it from applying. In the script, the same failure is a warning and every other skill still installs.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| **Extra accounts as `CLAUDE_CONFIG_DIR` directories**             | A settings file can set the variable, but measured on 2.1.318 that moves the configuration and leaves `.claude.json` and the keychain item behind, so `claude:as` sets it in the launch environment. The primary never sets it, because any value at all, even `~/.claude`, renames the keychain item and would look like a sign-out. Accounts are found by listing `~/.claude-accounts`, with no list in `.chezmoidata.toml`: a name in the repository would add nothing the directory does not already say.                                                                                                                                                                                                                                                                                                                                                                                      |
| **Symlinks over a rendered copy per account**                     | chezmoi maps one source entry to one target and cannot create a variable number of targets from data, so a per-account copy would need a script and could drift. The symlinks point at the files chezmoi already manages, so `chezmoi apply` reaches every account at once. A second account writing through the link changes the same `~/.claude/settings.json`, and the change still has to be copied into `private_settings.json.tmpl` by hand, because `chezmoi add` would replace the template with rendered output. Layering the shared file with `--settings` would keep `/model` per account, but a launch without the flag would then run with no guard hooks.                                                                                                                                                                                                                            |
| **`CLAUDE_CODE_PLUGIN_CACHE_DIR` over the plugin seed directory** | The seed looks read-only and safe, and it passes on a small fixture. At real scale 36 of 49 enabled plugins missed: it derives a version from the marketplace entry and never reads `installed_plugins.json`, so a plugin with a `sha` source and its own version number is never found. A shared root had no misses with two accounts running at once. Symlinking `plugins` also works, but an account would then write its own path into the shared registry.                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| **The primary's `.claude.json` as `--mcp-config`**                | MCP servers have no file-based user scope: `mcpServers` in `settings.json` is ignored, and copying the key into each account's `.claude.json` means writing a file Claude Code locks without that lock. The flag reads the primary's file in place, tolerates the other keys, and always reflects the current definitions. It needs the `=` form and an `mcpServers` key, or it swallows the next argument or fails.                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| **One Chrome profile per account over a `--user-data-dir` each**  | In the client code the relay needs nothing from the native host, and login, `deviceId` and relay connection are per profile, so a separate data directory adds no isolation. It would cost a second Chrome process and leave that directory without native messaging manifests. Chrome recommends profiles for keeping accounts apart, and the name starts with `Profile ` because Claude Code scans only `Default` and `Profile *` for the extension.                                                                                                                                                                                                                                                                                                                                                                                                                                             |
