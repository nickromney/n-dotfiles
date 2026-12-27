# shellcheck shell=zsh
#
# ============================================================================
# ZSH Configuration
# ============================================================================
#
# Table of Contents:
#   1. History           - Command history settings
#   2. Environment       - Editor, language, word chars
#   3. Homebrew          - Package manager setup + BREW_PREFIX cache
#   4. Init Caching      - Cache tool init scripts for faster startup
#   5. Key Bindings      - Word/line navigation, history search
#   6. Completions       - compinit, Docker, Azure CLI, kubectl
#   7. Tool Init         - Starship, rbenv, zoxide, fzf, uv
#   8. Plugins           - zsh-autosuggestions, zsh-syntax-highlighting
#   9. FNM               - Fast Node Manager
#  10. Local Environment - ~/.local/bin/env
#  11. ZScaler Certs     - Corporate proxy certificates
#  12. 1Password SSH     - SSH agent socket
#  13. PATH Management   - Additional paths, deduplication
#  14. Podman            - Docker compatibility socket
#  15. Aliases           - Navigation, git, files, editors, fzf combos
#  16. SlicerVM          - sup/slicer-up, sdn/slicer-down, slicer-status, SLICER_URL
#  17. direnv            - Directory-based environment
#  18. AeroSpace         - Orphan detection, workspace snap, config reload
#
# Performance: ~100ms startup (cached) - see README.md for benchmarks
# Reload with cache rebuild: sz
# ============================================================================

#
# 1. History
#
# set the location and filename of the history file
export HISTFILE="$HOME/.zsh_history"

# set the maximum number of lines to be saved in the history file
export HISTSIZE="100000"
export SAVEHIST="$HISTSIZE"
# enable comments "#" expressions in the prompt shell
setopt INTERACTIVE_COMMENTS
# append new history entries to the history file
setopt APPEND_HISTORY
# save each command to the history file as soon as it is executed
setopt INC_APPEND_HISTORY
# ignore recording duplicate consecutive commands in the history
setopt HIST_IGNORE_DUPS
# ignore commands that start with a space in the history
setopt HIST_IGNORE_SPACE

#
# 2. Environment
#
export EDITOR="nvim"
export SUDO_EDITOR="$EDITOR"
# Only export a locale that actually exists. macOS ships every locale
# precompiled, so this was safe there for years; glibc only has what locale-gen
# generated, and naming an absent locale makes Perl-backed tools (shasum among
# them) print a 14-line warning to stderr on every call. bootstrap-omarchy.sh
# generates it; this guard keeps a not-yet-bootstrapped host quiet.
# The $LANG test short-circuits the subshell once the system locale is set.
if [[ "$LANG" != "en_GB.UTF-8" ]] &&
  locale -a 2>/dev/null | grep -qiE '^en_GB\.utf-?8$'; then
  export LANG="en_GB.UTF-8"
fi
export WORDCHARS="" # Specify word boundaries for command line navigation
_ZSH_COMMAND_MODE=false
[[ -o interactive && -n "${ZSH_EXECUTION_STRING:-}" ]] && _ZSH_COMMAND_MODE=true

#
# 3. Homebrew
#
if [[ "$OSTYPE" == "darwin"* ]]; then
  if [[ -d "/opt/homebrew" ]]; then
    BREW_PREFIX="/opt/homebrew"
    if [[ "$_ZSH_COMMAND_MODE" == "true" ]]; then
      export PATH="/opt/homebrew/bin:/opt/homebrew/sbin:$PATH"
    else
      eval "$(/opt/homebrew/bin/brew shellenv)"
    fi
  elif [[ -d "/usr/local/Homebrew" ]]; then
    BREW_PREFIX="/usr/local"
    if [[ "$_ZSH_COMMAND_MODE" == "true" ]]; then
      export PATH="/usr/local/bin:$PATH"
    else
      eval "$(/usr/local/bin/brew shellenv)"
    fi
  fi
elif [[ -x "$HOME/.linuxbrew/bin/brew" ]]; then
  BREW_PREFIX="$HOME/.linuxbrew"
  if [[ "$_ZSH_COMMAND_MODE" == "true" ]]; then
    export PATH="$BREW_PREFIX/bin:$BREW_PREFIX/sbin:$PATH"
  else
    eval "$("$BREW_PREFIX/bin/brew" shellenv)"
  fi
elif [[ -x "/home/linuxbrew/.linuxbrew/bin/brew" ]]; then
  BREW_PREFIX="/home/linuxbrew/.linuxbrew"
  if [[ "$_ZSH_COMMAND_MODE" == "true" ]]; then
    export PATH="$BREW_PREFIX/bin:$BREW_PREFIX/sbin:$PATH"
  else
    eval "$("$BREW_PREFIX/bin/brew" shellenv)"
  fi
fi

#
# 4. Init Script Caching
#
# Cache tool init scripts to avoid regenerating on every shell startup.
# Cache is cleared and rebuilt when running `sz` (source zshrc).
# Manual clear: rm -rf ~/.cache/zsh-init
#
_ZSH_CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/zsh-init"
mkdir -p "$_ZSH_CACHE_DIR"

_cache_init() {
  local name="$1"
  local cmd="$2"
  local cache_file="$_ZSH_CACHE_DIR/$name.zsh"
  local temp_file

  if [[ "$_ZSH_COMMAND_MODE" == "true" ]]; then
    return 0
  fi

  # Generate cache if it doesn't exist
  if [[ ! -f "$cache_file" ]]; then
    temp_file="$(mktemp "$_ZSH_CACHE_DIR/$name.XXXXXX")" || return 1
    if ! eval "$cmd" >"$temp_file" 2>/dev/null; then
      echo "Warning: Failed to cache $name initialization" >&2
      rm -f "$temp_file"
      return 1
    fi
    mv "$temp_file" "$cache_file"
  fi
  source "$cache_file"
}

_dedupe_path() {
  typeset -gaU path
  local arkade_bin="$HOME/.arkade/bin"
  path=(${(s/:/)PATH})
  path=(${(M)path:#?*})
  path=("${(@)path:#$arkade_bin}")
  [[ -d "$arkade_bin" ]] && path+=("$arkade_bin")
  export PATH
}

#
# 5. Key Bindings
#

# Word navigation
if [[ "$OSTYPE" == "darwin"* ]]; then
  bindkey "^[^[[C" forward-word  # Option + Right
  bindkey "^[^[[D" backward-word # Option + Left
else
  bindkey "^[[1;5C" forward-word  # Ctrl + Right
  bindkey "^[[1;5D" backward-word # Ctrl + Left
fi

# Line navigation
bindkey "^A" beginning-of-line   # Ctrl + A
bindkey "^E" end-of-line         # Ctrl + E
bindkey "^[[H" beginning-of-line # Home
bindkey "^[[F" end-of-line       # End

# History search
bindkey "^[[A" history-beginning-search-backward # Up arrow
bindkey "^[[B" history-beginning-search-forward  # Down arrow

#
# Early PATH bootstrap for tool initialization
#
# Some tools (e.g., starship via mise) may live outside the default PATH.
# Add common user-managed bins before the completion and tool init checks run.
declare -a early_paths=(
  "$HOME/.local/bin"
  "$HOME/.cargo/bin"
  "$HOME/slicer-mac"
  "$HOME/.local/share/mise/shims"
  "$HOME/Library/Application Support/com.silo.desktop/bin"
  "$HOME/.lmstudio/bin"
  "$HOME/.omlx/bin"
  "$HOME/.ollama/bin"
  "$HOME/.vmlx/bin"
)

for path_entry in "${early_paths[@]}"; do
  if [ -d "$path_entry" ] && [[ ":$PATH:" != *":$path_entry:"* ]]; then
    export PATH="$path_entry:$PATH"
  fi
done

#
# 6. Completions
#
if [[ "$_ZSH_COMMAND_MODE" != "true" ]]; then
  # Add user-managed completion directories before compinit runs.
  if [[ -d "$HOME/.docker/completions" ]]; then
    fpath=("$HOME/.docker/completions" $fpath)
  fi

  # -Uz ensures that compinit is loaded as a pure function according
  #  to zsh's standards, without interference from any aliases defined.
  #  Use the cache dir so `sz` also rebuilds completion metadata.
  _ZSH_COMPDUMP="$_ZSH_CACHE_DIR/zcompdump"
  if [[ -f "$_ZSH_COMPDUMP" ]]; then
    autoload -Uz compinit && compinit -C -i -d "$_ZSH_COMPDUMP"
  else
    autoload -Uz compinit && compinit -i -d "$_ZSH_COMPDUMP"
  fi

  # Docker CLI completion
  # Generate once with:
  #   mkdir -p ~/.docker/completions
  #   docker completion zsh > ~/.docker/completions/_docker

  # Enable bash-style completion support for tools that do not ship native zsh
  # completions.
  if command -v az >/dev/null 2>&1 || command -v tofu >/dev/null 2>&1; then
    autoload -Uz bashcompinit && bashcompinit
  fi

  # Azure CLI completion
  if [[ -n "$BREW_PREFIX" ]] && command -v az >/dev/null 2>&1; then
    AZ_COMPLETION="$BREW_PREFIX/etc/bash_completion.d/az"
    [ -f "$AZ_COMPLETION" ] && source "$AZ_COMPLETION"
  fi

  # OpenTofu completion
  if command -v tofu >/dev/null 2>&1; then
    complete -o nospace -C "$(command -v tofu)" tofu
  fi

  # kubectl completion and aliases
  if command -v kubectl >/dev/null 2>&1; then
    _cache_init kubectl "kubectl completion zsh"
    # shellcheck disable=SC1091
    DOTFILES_DIR="${DOTFILES_DIR:-$HOME/Developer/personal/n-dotfiles}"
    [[ -f "$DOTFILES_DIR/scripts/kubectl-aliases.sh" ]] && source "$DOTFILES_DIR/scripts/kubectl-aliases.sh"
    # Without the checkout there is no k alias to complete.
    # In zsh, use compdef instead of bash's complete
    (( ${+aliases[k]} )) && compdef _kubectl k
  fi

  # GitKraken CLI completion
  if command -v gk >/dev/null 2>&1; then
    _cache_init gk "gk completion zsh"
  fi
fi

# Local environment will be sourced later in the file

# Completion menu
zstyle ':completion:*:*:*:*:*' menu select
bindkey '^[[Z' reverse-menu-complete

if [[ "$_ZSH_COMMAND_MODE" == "true" ]]; then
  _dedupe_path
  return 0
fi

#
# 7. Tool Init
#

# Starship prompt
if command -v starship >/dev/null 2>&1; then
  _cache_init starship "starship init zsh"
fi

# Rbenv
if command -v rbenv >/dev/null 2>&1; then
  eval "$(rbenv init -)"
fi

# Zoxide
ZOXIDE_AVAILABLE=false
if command -v zoxide >/dev/null 2>&1; then
  _cache_init zoxide "zoxide init zsh"
  ZOXIDE_AVAILABLE=true
fi

# FZF configuration
FZF_AVAILABLE=false
if command -v fzf >/dev/null 2>&1; then
  FZF_AVAILABLE=true
  _cache_init fzf "fzf --zsh"

  export FZF_DEFAULT_OPTS="--height 100% --layout reverse --preview-window=wrap"
  export FZF_CTRL_R_OPTS="--preview 'echo {}'"

  # Only set FD command if fd/find is available
  if command -v fd >/dev/null 2>&1; then
    export FZF_CTRL_T_COMMAND="fd --exclude .git --hidden --follow"
  fi

  # Preview file content using bat (if available)
  if command -v bat >/dev/null 2>&1; then
    export FZF_CTRL_T_OPTS="
      --walker-skip .git,node_modules,target
      --preview 'bat -n --color=always {}'
      --bind 'ctrl-/:change-preview-window(down|hidden|)'"
  fi
fi

# UV tools
if command -v uv >/dev/null 2>&1; then
  _cache_init uv "uv generate-shell-completion zsh"
fi

#
# 8. Plugins
#
if [[ "$_ZSH_COMMAND_MODE" != "true" ]]; then
  if [[ -n "$BREW_PREFIX" ]]; then
    # macOS Homebrew or Homebrew-on-Linux (Brewfile.posix's documented
    # generic-Linux route) — same layout either way.
    ZSH_AUTOSUGGESTIONS="$BREW_PREFIX/share/zsh-autosuggestions/zsh-autosuggestions.zsh"
    ZSH_SYNTAX_HIGHLIGHTING="$BREW_PREFIX/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
  else
    # Arch/Omarchy pacman packages (no Brewfile on that path — see
    # omarchy/README.md). Not covered: apt-installed zsh plugins on
    # Debian/Ubuntu without Homebrew, which use a different layout again;
    # this repo's documented Linux path is Homebrew-on-Linux, not raw apt.
    ZSH_AUTOSUGGESTIONS="/usr/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh"
    ZSH_SYNTAX_HIGHLIGHTING="/usr/share/zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
  fi

  [ -f "$ZSH_AUTOSUGGESTIONS" ] && source "$ZSH_AUTOSUGGESTIONS"
  [ -f "$ZSH_SYNTAX_HIGHLIGHTING" ] && source "$ZSH_SYNTAX_HIGHLIGHTING"
fi

#
# 9. Local Environment
#
[ -f "$HOME/.local/bin/env" ] && source "$HOME/.local/bin/env"

#
# 10. ZScaler Certs
#
ZSCALER_CERT_DIR="$HOME/.zscalerCerts"
if [ -d "$ZSCALER_CERT_DIR" ]; then
  ZSCALER_CA_BUNDLE="$ZSCALER_CERT_DIR/zscalerCAbundle.pem"
  AZURE_CA_CERT="$ZSCALER_CERT_DIR/azure-cacert.pem"

  # Only set environment variables if certificate files exist
  [ -f "$ZSCALER_CA_BUNDLE" ] && export AWS_CA_BUNDLE="$ZSCALER_CA_BUNDLE"
  [ -f "$ZSCALER_CA_BUNDLE" ] && export CURL_CA_BUNDLE="$ZSCALER_CA_BUNDLE"
  [ -f "$ZSCALER_CA_BUNDLE" ] && export GIT_SSL_CAINFO="$ZSCALER_CA_BUNDLE"
  [ -f "$ZSCALER_CA_BUNDLE" ] && export NODE_EXTRA_CA_CERTS="$ZSCALER_CA_BUNDLE"
  [ -f "$AZURE_CA_CERT" ] && export REQUESTS_CA_BUNDLE="$AZURE_CA_CERT"
  [ -f "$ZSCALER_CA_BUNDLE" ] && export SSL_CERT_FILE="$ZSCALER_CA_BUNDLE"
fi

#
# 12. 1Password SSH Agent
#
if command -v op >/dev/null 2>&1; then
  # 1Password CLI is installed
  if [[ "$OSTYPE" == "darwin"* ]]; then
    # macOS
    OP_SOCKET_PATH="$HOME/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"
    if [ -S "$OP_SOCKET_PATH" ]; then
      # Create ~/.1password directory if it doesn't exist
      mkdir -p "$HOME/.1password"
      # Create symlink for easier access if it doesn't exist or is broken
      if [ ! -L "$HOME/.1password/agent.sock" ] || [ ! -e "$HOME/.1password/agent.sock" ]; then
        ln -sf "$OP_SOCKET_PATH" "$HOME/.1password/agent.sock"
      fi
      # Set the environment variable
      export SSH_AUTH_SOCK="$HOME/.1password/agent.sock"
    fi
  else
    # Linux
    OP_SOCKET_PATH="$HOME/.1password/agent.sock"
    if [ -S "$OP_SOCKET_PATH" ]; then
      export SSH_AUTH_SOCK="$OP_SOCKET_PATH"
    fi
  fi
fi

#
# 12. PATH Management
#
declare -a paths=(
  "$HOME/.local/bin"
  "$HOME/.cargo/bin"
  "$HOME/slicer-mac"
  "$HOME/.local/share/mise/shims"
  "$HOME/Library/Application Support/com.silo.desktop/bin"
  "$HOME/.lmstudio/bin"
  "$HOME/.omlx/bin"
  "$HOME/.ollama/bin"
  "$HOME/.vmlx/bin"
)

for path_entry in "${paths[@]}"; do
  if [ -d "$path_entry" ] && [[ ":$PATH:" != *":$path_entry:"* ]]; then
    export PATH="$path_entry:$PATH"
  fi
done

# De-duplicate PATH and remove empty entries.
_dedupe_path

#
# 13. Podman
#
if command -v podman >/dev/null 2>&1; then
  if PODMAN_SOCKET=$(podman machine inspect --format '{{.ConnectionInfo.PodmanSocket.Path}}' 2>/dev/null) && [ -n "$PODMAN_SOCKET" ]; then
    export DOCKER_HOST="unix://$PODMAN_SOCKET"
  fi
fi

#
# 14. Aliases
#

# Navigation aliases - conditionally created based on available tools
DEVELOPER_DIR="$HOME/Developer"
if $ZOXIDE_AVAILABLE; then
  # If zoxide is available, use it for navigation
  alias o="z"

  # Only create cdd if the Developer directory exists
  if [ -d "$DEVELOPER_DIR" ]; then
    alias cdd='z "$HOME/Developer"'
  fi
else
  # Fallback if zoxide is not available
  if [ -d "$DEVELOPER_DIR" ]; then
    alias cdd='cd "$HOME/Developer"'
  fi
fi

# File browser
function y() {
  local tmp cwd
  tmp="$(mktemp -t "yazi-cwd.XXXXXX")"
  command yazi "$@" --cwd-file="$tmp"
  IFS= read -r -d '' cwd <"$tmp"
  [ -n "$cwd" ] && [ "$cwd" != "$PWD" ] && [ -d "$cwd" ] && builtin cd -- "$cwd"
  command rm -f -- "$tmp"
}

# Keep Yazi's directory in sync when exiting a shell opened from inside Yazi.
if [[ -n "$YAZI_ID" ]] && command -v ya >/dev/null 2>&1; then
  autoload -Uz add-zsh-hook
  _yazi_cd() {
    ya emit cd "$PWD"
  }
  add-zsh-hook zshexit _yazi_cd
fi

# Git aliases
if command -v git >/dev/null 2>&1; then
  alias gs='git status'
  alias gc='git commit'
  alias gsm='git switch main && git pull'
  alias gmain='git switch main && git pull'

  # Only add lazygit alias if it's available
  if command -v lazygit >/dev/null 2>&1; then
    alias g="lazygit"
    alias lg="lazygit"
  fi
fi

# Docker/Container aliases
if command -v lazydocker >/dev/null 2>&1; then
  alias d="lazydocker"
  alias ld="lazydocker"
fi

# File listing aliases
if command -v eza >/dev/null 2>&1; then
  alias e="eza"
  alias l="eza --oneline"
  alias tree="eza --tree"
else
  alias l="ls -1"
fi
alias ll="ls -al"

# Editor aliases
if command -v nvim >/dev/null 2>&1; then
  alias n="nvim"
fi

# Codex app helper (the desktop app command is macOS-only). Do not probe it
# during shell startup: native/self-installing CLI wrappers may perform network
# or app-launch work even for `--help`, which can block a new terminal.
if [[ "$OSTYPE" == "darwin"* ]] && ! command -v capp >/dev/null 2>&1 && command -v codex >/dev/null 2>&1; then
  capp() {
    local target_dir
    target_dir="$(git rev-parse --show-toplevel 2>/dev/null)" || target_dir="$PWD"
    codex app "$target_dir"
  }
fi

# FZF combination aliases - only if required tools are available
if $FZF_AVAILABLE; then
  alias f="fzf"

  if command -v bat >/dev/null 2>&1; then
    alias bf="fzf --preview='bat --color=always --style=numbers --line-range=:500 {}' | xargs bat"

    if command -v nvim >/dev/null 2>&1; then
      alias nf="fzf --preview='bat --color=always --style=numbers --line-range=:500 {}' | xargs nvim"
    fi

    if command -v pbcopy >/dev/null 2>&1; then
      alias pf="fzf --preview='bat --color=always --style=numbers --line-range=:500 {}' | pbcopy"
    fi
  fi
fi

# Utility aliases
# sz clears init cache and reloads zshrc (forces tool init rebuild)
alias sz='rm -rf "${XDG_CACHE_HOME:-$HOME/.cache}/zsh-init" && source ~/.zshrc'

# AWS Lambda virtual environment alias - check if directory exists first
AWS_LAMBDA_VENV="$HOME/.venvs/aws-lambda/bin/activate"
if [ -f "$AWS_LAMBDA_VENV" ]; then
  alias aws-lambda-env='source "$AWS_LAMBDA_VENV"'
fi

#
# 15. SlicerVM
#

if [[ -x "$HOME/slicer-mac/slicer-mac" ]]; then
  export SLICER_URL="$HOME/slicer-mac/slicer.sock"
  _cache_init slicer-mac "slicer-mac completion zsh | grep -v '^Licensed'"
  slicer-down() {
    if [[ -n "$1" ]]; then
      if slicer vm shutdown "$1"; then
        echo "SlicerVM $1 stopped."
      else
        echo "Failed to stop SlicerVM $1."
      fi
    else
      if pkill -f "slicer-mac up"; then
        echo "SlicerVM stopped."
      else
        echo "SlicerVM is not running."
      fi
    fi
  }
  alias sdn=slicer-down
  slicer-logs() {
    slicer vm logs "${1:-slicer-1}" --lines "${2:-50}"
  }
  slicer-shell() {
    slicer vm shell "${1:-slicer-1}" --uid 1000
  }
  slicer-status() {
    if pgrep -f "slicer-mac up" >/dev/null 2>&1; then
      echo "SlicerVM is running (pid $(pgrep -f 'slicer-mac up'))."
      slicer vm list
    else
      echo "SlicerVM is not running."
    fi
  }
  slicer-up() {
    echo "Starting SlicerVM... (log: ~/slicer-mac/daemon.log)"
    (cd "$HOME/slicer-mac" && ./slicer-mac up "$@" >daemon.log 2>&1) &
    disown
  }
  alias sup=slicer-up
fi

if command -v slicer >/dev/null 2>&1; then
  _cache_init slicer "slicer completion zsh | grep -v '^Licensed'"
fi

#
# 16. direnv
#
if command -v direnv >/dev/null 2>&1; then
  _cache_init direnv "direnv hook zsh"
fi

#
# 17. mise (polyglot runtime manager)
#
# Not run through _cache_init: mise activate's output bakes in a literal
# `export PATH='...'` snapshot of the PATH at generation time, so caching it
# would freeze PATH to whatever it was on first run instead of recomputing
# it fresh each shell (matching bash/.bashrc, which already evals this
# uncached). mise itself is a fast native binary, so this isn't a
# performance concern the way shell-completion generators are.
if command -v mise >/dev/null 2>&1; then
  eval "$(mise activate zsh)"
fi

#
# 18. AeroSpace
#
if command -v aerospace >/dev/null 2>&1; then
  # Map app bundle IDs to their expected AeroSpace workspace.
  # Mirrors the on-window-detected rules in aerospace.toml.
  typeset -gA _AERO_WS_MAP
  _AERO_WS_MAP=(
    com.mitchellh.ghostty            T
    net.kovidgoyal.kitty             T
    com.jetbrains.rubymine           Y
    com.jetbrains.webstorm           Y
    com.todesktop.230313mzl4w4u92    Y
    com.openai.codex                 Y
    com.axosoft.gitkraken            Y
    com.apple.finder                 U
    com.apple.Preview                U
    com.docker.docker                U
    com.jamfsoftware.selfservice.mac U
    com.TechSmith.Snagit             U
    io.balena.etcher                 U
    com.DigiDNA.iMazing3Mac          U
    com.asiafu.Bloom                 U
    com.google.Chrome                W
    com.brave.Browser                I
    com.apple.Safari                 I
    org.mozilla.firefox              I
    com.microsoft.Excel              O
    com.microsoft.Word               O
    com.apple.Notes                  P
    md.obsidian                      P
    com.spotify.client               P
    com.culturedcode.ThingsMac       P
    com.anthropic.claudefordesktop   P
    com.hey.app.desktop              '['
    com.microsoft.Outlook            '['
    com.apple.MobileSMS              ']'
    com.microsoft.teams2             ']'
    net.whatsapp.WhatsApp            ']'
    com.tinyspeck.slackmacgap        ']'
    us.zoom.xos                      ']'
  )

  # aerospace-report: show all open windows and their current workspace
  aerospace-report() {
    aerospace list-windows --all --format '%{workspace} %{app-name}' 2>/dev/null \
      | sort \
      | awk '{ws=$1; $1=""; printf "  %-4s %s\n", ws, substr($0,2)}'
  }
  alias ar='aerospace-report'

  # aerospace-orphans: report windows not in their expected workspace
  aerospace-orphans() {
    local found=false
    while IFS=' ' read -r win_id ws rest; do
      local bundle_id="${rest##* }"
      local app_name="${rest% *}"
      local expected="${_AERO_WS_MAP[$bundle_id]}"
      if [[ -n "$expected" && "$ws" != "$expected" ]]; then
        printf '  %-36s  current: %-4s expected: %s\n' "$app_name" "$ws" "$expected"
        found=true
      fi
    done < <(aerospace list-windows --all --format '%{window-id} %{workspace} %{app-name} %{app-bundle-id}' 2>/dev/null)
    if ! $found; then
      echo "All mapped apps are in their expected workspaces."
    fi
  }

  # aerospace-snap: move all misplaced windows to their correct workspace
  # Analogous to 'sz' for .zshrc — snaps everything into place
  # 'as' shadows /usr/bin/as (assembler) which is never used interactively
  aerospace-snap() {
    local -a ws_order=(W T Y U I O P '[' ']')
    local -A ws_label
    ws_label=(W Work T Terminal Y YDE U Utilities I Internet O Office P Productivity '[' Email ']' Messaging)
    local snapped=0
    local -A seen ws_lines

    while IFS=' ' read -r win_id ws rest; do
      local bundle_id="${rest##* }"
      local app_name="${rest% *}"
      local expected="${_AERO_WS_MAP[$bundle_id]}"
      [[ -z "$expected" ]] && continue
      if [[ "$ws" != "$expected" ]]; then
        aerospace move-node-to-workspace --window-id "$win_id" "$expected" 2>/dev/null
        ((snapped++)) || true
        ws="$expected"
      fi
      local key="${ws}:${app_name}"
      [[ -n "${seen[$key]}" ]] && continue
      seen[$key]=1
      ws_lines[$ws]+="$(printf '  %-2s  %-12s  %s' "$ws" "${ws_label[$ws]}" "$app_name")"$'\n'
    done < <(aerospace list-windows --all \
      --format '%{window-id} %{workspace} %{app-name} %{app-bundle-id}' 2>/dev/null)

    for ws in "${ws_order[@]}"; do
      [[ -n "${ws_lines[$ws]}" ]] && printf '%s' "${ws_lines[$ws]}"
    done
    echo
    if (( snapped > 0 )); then
      echo "  Snapped $snapped window(s)."
    else
      echo "  All apps in expected workspaces."
    fi
  }
  alias as='aerospace-snap'

  # aerospace-reload: reload AeroSpace config (like 'sz' reloads .zshrc)
  aerospace-reload() {
    aerospace reload-config && echo "AeroSpace config reloaded."
  }

  # Auto-snap on login shell (i.e. when Ghostty/Kitty opens, not every tab/pane)
  if [[ -o login ]]; then
    aerospace-snap &>/dev/null &!
  fi
fi

# BEGIN superterm
if command -v superterm >/dev/null 2>&1; then
  eval "$(superterm shell-init zsh)"
fi
# END superterm
