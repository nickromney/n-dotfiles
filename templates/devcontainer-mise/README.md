# DevContainer Template (mise)

This template adds a DevContainer wired to mise for per-project tool versions.

## Usage

1. Copy this folder into your project as `.devcontainer/`.
2. Add a `mise.toml` in the project root with required tools.
3. Rebuild the DevContainer.

## Mounts

The template includes a small set of explicit host mounts:

- `~/.ssh/known_hosts` mounted read-only to `/etc/ssh/ssh_known_hosts`, so known servers are trusted in the container too. Create the file on the host if it is missing (`touch ~/.ssh/known_hosts`), or the container will not start.
- `~/.gitconfig` mounted read-only to `/home/vscode/.gitconfig`.
- A named Docker volume at `/mnt/mise-data` for shared mise caches.

Remove any mounts you do not want to expose to containers.

## SSH

No private key or SSH configuration is copied or mounted. Git and `ssh` in the container ask the SSH agent on
the host, and with 1Password each use still needs your approval there.

- **VS Code** forwards the host's agent by itself, using the `SSH_AUTH_SOCK` it was started with. For 1Password,
  start it from a shell that sets that variable to the 1Password agent's socket (this repo's shell files do) with
  `code .`, or set it as 1Password's
  [agent compatibility notes](https://developer.1password.com/docs/ssh/agent/compatibility/) describe.
- **Other tools** (the `devcontainer` CLI, for example) may not forward it. With Docker Desktop on a Mac, add this
  to `mounts`, and `"SSH_AUTH_SOCK": "/run/host-services/ssh-auth.sock"` to `remoteEnv`:

  ```json
  "source=/run/host-services/ssh-auth.sock,target=/run/host-services/ssh-auth.sock,type=bind"
  ```

Check it in the container with `ssh-add -l`. It should list your keys. Host aliases from your own `~/.ssh/config`
are not available there.

## Notes

- `MISE_DATA_DIR` points at `/mnt/mise-data` and `PATH` includes `/mnt/mise-data/shims`.
- `postCreate.sh` adds `mise activate` lines to `.bashrc` and `.zshrc` if missing.
- `postStart.sh` runs `mise install` when a `mise.toml` is present.

## Two-way Door

To roll back, delete `.devcontainer/` from the project and remove the named volume
(`mise-data-volume`) if you no longer want cached tool downloads.
