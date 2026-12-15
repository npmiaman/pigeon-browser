# Pigeon Browser

Pigeon in your editor. Run browser agents (each its own browser, with its own logins, country and language), keep your leads, comments, posts, DMs and calendar in one dashboard, and talk to all of it through a chat that runs on your own Claude Code.

## Install

**macOS**, in Terminal:

```sh
curl -fsSL https://github.com/npmiaman/pigeon-browser/releases/latest/download/install.sh | sh
```

**Windows**, in PowerShell:

```powershell
irm https://github.com/npmiaman/pigeon-browser/releases/latest/download/install.ps1 | iex
```

It installs the browser and this extension together:

- **Pigeon Browser** goes into a `Pigeon` folder in your home folder, with its own Python and browser engine. Nothing else on your computer is changed.
- **The extension** goes into every VS Code, Cursor and Windsurf it finds.

Then open your editor and click the Pigeon icon in the left bar. Takes about 5 minutes the first time, mostly the browser download.

Already have the extension? Click the Pigeon icon and choose **Install Pigeon Browser**: it runs the same installer in a terminal you can watch.

## Updates

Automatic. The extension checks for a new release every few hours, updates itself and Pigeon Browser, and asks you to reload. To check now: Command Palette → **Pigeon Browser: Check for Updates**.

## You'll need

- macOS or Windows 10/11. On a Mac, Apple silicon on macOS 15 or later is ready to go; Intel Macs and older macOS need Apple's command line tools first (`xcode-select --install`). Windows support is new: tell us what breaks. Linux is coming.
- [Claude Code](https://claude.com/claude-code), logged in to your Claude account, for the chat. Pigeon uses your Claude login, never an API key.

## Where your stuff lives

Everything stays on your computer: agents in `Pigeon/profiles`, work in `Pigeon/runs`, chats in the editor's own storage. Pigeon never posts, comments or sends a DM without you approving the exact text.

## Uninstall

Remove the extension from the editor's Extensions view, then delete the `Pigeon` folder in your home folder (that also deletes your agents and their logins). On a Mac, also delete `~/Library/Application Support/Pigeon Browser`; on Windows, `%LOCALAPPDATA%\Pigeon Browser`.

## Private beta

Pigeon is in private beta. Questions, bugs, or want in properly: [aman@trypigeon.in](mailto:aman@trypigeon.in) or [grab 30 minutes](https://calendly.com/aman-trypigeon/30min).
