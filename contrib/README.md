# kiro-cli browser login helpers

`kiro-cli login` uses the device flow when it thinks it runs on a remote machine: in WSL, or in an SSH session. Some organizations do not allow the device flow. These two scripts make `kiro-cli login` use the normal browser sign-in in those places.

Both scripts send every command except `login` to `kiro-cli` unchanged. Put them in a folder on your PATH, for example `~/bin`.

## kiro-wsl

Use on WSL.

Install:

```bash
mkdir -p ~/.local/bin && curl -fsSL -o ~/.local/bin/kiro-wsl https://raw.githubusercontent.com/dirkpetersen/Kiro/headless/contrib/kiro-wsl && chmod +x ~/.local/bin/kiro-wsl
```

```bash
kiro-wsl login             # sign in with the Windows browser
kiro-wsl login myserver    # sign in, then copy the login to myserver
```

`kiro-cli` finds "microsoft" in `/proc/sys/kernel/osrelease`. The script hides that file in a user namespace (`unshare -rm`) and opens the sign-in pages with `wslview`.

With a host name, the script first connects to the host with ssh:

- If `kiro-cli` is not installed there, it stops and tells you to run `curl -fsSL https://cli.kiro.dev/install | bash` on the host.
- If `kiro-cli` is installed, the script creates `~/.local/share/kiro-cli` on the host if necessary.

After a successful login, it copies `~/.local/share/kiro-cli/data.sqlite3` to the host with scp. That file also holds your saved chats and settings, so the copy replaces the host's. The script keeps the host's old file as `data.sqlite3.bak`.

On a Linux machine that is not WSL, `kiro-wsl login <host>` runs the normal `kiro-cli login` and then does the same check and copy.

Needs: `unshare` with unprivileged user namespaces, `wslview` (package `wslu`), and `ssh`/`scp` for the copy.

## kiro-ssh

Use on a headless machine that you reach with SSH.

```bash
kiro-ssh login
```

`kiro-cli` finds the `SSH_*` variables. The script removes them, runs `kiro-cli` in the background, and shows each sign-in link. There are two steps: the Kiro portal, then your identity provider.

For each step:

1. Ctrl+click the link, or copy all of it, into the browser on your own computer.
2. Sign in. The browser then shows an error page for `http://localhost:<port>/...`.
3. Copy that address from the address bar and paste it into the terminal. The script sends it to `kiro-cli` with curl.

If you forward the ports, you do not have to paste. Each step finishes on its own:

```
# ~/.ssh/config on your own computer
Host myserver
    LocalForward 4649 localhost:4649
    LocalForward 6588 localhost:6588
```

`kiro-cli` used ports 4649 and 6588 in every test. If a port is busy, it can use another one, and you paste as usual.

Needs: `curl`.

## Security

`data.sqlite3` holds your refresh token. Anyone who has a copy is signed in as you. Its mode is `0600`. scp keeps that mode on a new file, but not on a file that already exists on the host.

The address that you paste holds a single-use code. Only the `kiro-cli` process that started the login can redeem it (PKCE).

## Test

```bash
contrib/test.sh
```

It runs both scripts with a fake `kiro-cli`, `ssh` and `scp`. It does not use the network and does not log in. Needs `python3` and `curl`. On WSL it skips the `kiro-wsl` part.

## Limits

- Tested with kiro-cli 3.11.1 and Microsoft Entra as the external identity provider.
- These scripts depend on how `kiro-cli` detects WSL and SSH. A new `kiro-cli` version can break them.
