#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# Detect Vanilla OS immutable host
is_vanilla_immutable() {
  local root_opts
  root_opts="$(findmnt -n -o OPTIONS / 2>/dev/null || true)"
  [[ -f /etc/os-release ]] && grep -qi '^ID=vanilla' /etc/os-release && \
    grep -Eq '(^|,)ro(,|$)' <<< "$root_opts"
}

# Detect WSL2
is_wsl() {
  grep -qiE '(microsoft|wsl)' /proc/version 2>/dev/null
}

ensure_collections() {
  local galaxy_bin="$1"
  "$galaxy_bin" collection install -r requirements.yml --upgrade >/dev/null
}

if is_vanilla_immutable; then
  echo "==> Detected immutable Vanilla OS host"
  VENV="$SCRIPT_DIR/.venv"
  if [[ ! -x "$VENV/bin/ansible-playbook" ]]; then
    if ! command -v uv >/dev/null 2>&1; then
      echo "==> Installing uv into ~/.local/bin..."
      curl -LsSf https://astral.sh/uv/install.sh | sh
      export PATH="$HOME/.local/bin:$PATH"
    fi
    uv venv "$VENV"
    uv pip install --python "$VENV/bin/python" ansible-core
  fi
  ensure_collections "$VENV/bin/ansible-galaxy"

  PHASE="${1:-all}"
  shift || true
  case "$PHASE" in
    system)
      pkexec "$VENV/bin/ansible-playbook" "$SCRIPT_DIR/vanillaos_system.yml" "$@"
      ;;
    user)
      "$VENV/bin/ansible-playbook" "$SCRIPT_DIR/vanillaos_user.yml" "$@"
      ;;
    containers)
      "$VENV/bin/ansible-playbook" -i "$SCRIPT_DIR/inventory/apx.podman_containers.yml" "$SCRIPT_DIR/vanillaos_containers.yml" "$@"
      ;;
    all)
      pkexec "$VENV/bin/ansible-playbook" "$SCRIPT_DIR/vanillaos_system.yml" "$@"
      "$VENV/bin/ansible-playbook" "$SCRIPT_DIR/vanillaos_user.yml" "$@"
      if [[ -f "$SCRIPT_DIR/inventory/apx.podman_containers.yml" ]]; then
        "$VENV/bin/ansible-playbook" -i "$SCRIPT_DIR/inventory/apx.podman_containers.yml" "$SCRIPT_DIR/vanillaos_containers.yml" "$@"
      fi
      ;;
    *)
      echo "Usage on Vanilla OS: ./run.sh [all|system|user|containers] [ansible-playbook args...]"
      exit 1
      ;;
  esac
  exit 0
fi

# Traditional mutable Linux / WSL2 bootstrap
if [[ -f /etc/fedora-release ]] && command -v dnf >/dev/null 2>&1; then
  # Ensure dnf5 Python bindings are present for Ansible on Fedora 41+
  if ! python3 -c "import libdnf5" 2>/dev/null; then
    echo "==> Installing python3-libdnf5 for Ansible dnf5 support..."
    sudo dnf install -y python3-libdnf5 || true
  fi
fi

if ! command -v ansible-playbook >/dev/null 2>&1; then
  echo "==> Bootstrapping Ansible..."
  if command -v dnf >/dev/null 2>&1; then
    sudo dnf install -y ansible-core python3-pip git
  elif command -v apt-get >/dev/null 2>&1; then
    sudo apt-get update -qq
    sudo apt-get install -y ansible-core python3-pip git
  elif command -v pacman >/dev/null 2>&1; then
    sudo pacman -Sy --noconfirm ansible-core python-pip git
  else
    echo "Unsupported package manager. Install ansible-core manually and re-run." >&2
    exit 1
  fi
fi

ensure_collections "ansible-galaxy"

PLAYBOOK="setup_workstation.yml"
if [[ "${1:-}" == "--wsl" ]]; then
  PLAYBOOK="setup_wsl.yml"
  shift
elif is_wsl; then
  echo "==> Detected WSL2 environment; using setup_wsl.yml"
  PLAYBOOK="setup_wsl.yml"
fi

echo "==> Running $PLAYBOOK..."
ansible-playbook "$PLAYBOOK" --ask-become-pass "$@"
