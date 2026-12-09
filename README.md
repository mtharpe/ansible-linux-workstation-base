[![CircleCI](https://dl.circleci.com/status-badge/img/gh/mtharpe/ansible-linux-workstation-base/tree/main.svg?style=svg)](https://dl.circleci.com/status-badge/redirect/gh/mtharpe/ansible-linux-workstation-base/tree/main)

# ansible-linux-workstation-base

Unified, scalable Ansible workstation configuration for Linux distributions — combining and modernizing the Fedora, Ubuntu, Pop!_OS, Arch-family (Manjaro/CachyOS/EndeavourOS/Garuda), RHEL-family (Rocky/AlmaLinux), Vanilla OS, and WSL2 workstation playbooks into one DRY, OS-version-aware repository.

## Supported Operating Systems & Versions

| Family | Distribution | Supported Versions | Desktop / Mode | Package & Repo Strategy |
| :--- | :--- | :--- | :--- | :--- |
| **RedHat** | **Fedora** | 42, 43, 44+ | GNOME, COSMIC Spin, Headless | `dnf5` (`python3-libdnf5`), RPM Fusion, HashiCorp/1Password/Twingate RPM repos, static `eza` & `satty` |
| **RedHat** | **Rocky / AlmaLinux** | 9, 10 (EL9 / EL10) | GNOME, Headless | `dnf`, CRB + EPEL + RPM Fusion Free, GitHub CLI RPM repo, static `eza` & `satty` |
| **Debian** | **Ubuntu** | 24.04 LTS (`noble`), 26.04 LTS (`resolute`) | GNOME, WSL2, Headless | `apt` (deb822), snap conflict removal, native `eza`/`alacritty` on 26.04, static `eza` + PPA `alacritty` on 24.04 |
| **Debian** | **Debian** | 12 (`bookworm`), 13 (`trixie`) | GNOME, WSL2, Headless | `apt`, native `eza` on 13 (`trixie`), static `eza` on 12 (`bookworm`), native `alacritty` |
| **Debian** | **Pop!_OS** | 22.04 LTS (`jammy`), 24.04 LTS (`noble`) | GNOME (22.04), COSMIC (24.04) | `apt` (no snapd), native COSMIC RON config writer on 24.04 |
| **Archlinux** | **Arch / Manjaro / CachyOS / EndeavourOS / Garuda** | Rolling (`latest`) | GNOME, COSMIC, Headless | `pacman` + auto-detected `paru`/`yay` (or `yay-bin` bootstrap), per-distro keyrings, native HashiCorp (`extra`), `eza`, `satty`, `kubectl` |
| **Immutable** | **Vanilla OS** | 2 / 3 (ABRoot + `apx`) | GNOME (Wayland) | `uv`-managed venv, `pkexec` system play (`/etc`, `/var`, `/usr/local`), user Flatpaks + pinned static CLI binaries, `containers.podman` `apx` play |

## Scalable Multi-OS Architecture

Instead of duplicating roles per distribution, `roles/os_detect` loads a four-layer variable cascade from most-general to most-specific:

```text
vars/os/default.yml                                   # universal defaults & pinned versions
  └─ vars/os/family/<os_family>.yml                   # RedHat.yml | Debian.yml | Archlinux.yml
       └─ vars/os/distro/<distribution>.yml           # Fedora.yml | Ubuntu.yml | Pop!_OS.yml | Rocky.yml | ...
            └─ vars/os/version/<distro>-<major>.yml   # Fedora-44.yml | Ubuntu-26.yml | Pop!_OS-24.yml | ...
```

### Adding a New OS Version or Desktop Environment
- **New OS version (e.g., Fedora 45 or Ubuntu 28.04)**: Drop a small override file in `vars/os/version/Fedora-45.yml` (or zero files if the distro defaults already match).
- **New Desktop Environment (e.g., KDE Plasma or Hyprland)**: Create `roles/<de>/tasks/main.yml` and add an `include_role` entry in `roles/desktop/tasks/main.yml`.

## Roles

- **`roles/os_detect`**: Normalizes OS facts, detects WSL2 & immutable root, loads the `vars/os/` cascade, and resolves the active desktop environment (`gnome`, `cosmic`, `kde`, `hyprland`, `none`).
- **`roles/common`**: Users, OS-family repos & package manager tuning, base/desktop/multimedia/font packages, `podman-docker` shim, sysctl, passwordless sudo, `firewalld`/`ufw`, WirePlumber ALSA keep-awake, zram + `fstrim`, SSH/fail2ban hardening, CUPS printing, bash/fish + tmux/TPM + Starship + FiraCode Nerd Font, plus optional portable workstation features (custom CA cert trust, 1Password/Bitwarden polkit policies, USB4 dock/BT wake udev rules, automatic timezone polkit, YubiKey LUKS/U2F unlock).
- **`roles/third_party`**: Feature-flagged installers across RPM, APT, AUR, Flatpak, and static binaries (`eza`, `alacritty`, `chrome`, `vscode`, `kubectl` `v1.37`, `claude`, `claude_desktop`, `slack`, `zoom`, `cider`, `spotify`, `twingate` + optional account switcher, `docker`, `gcloud_sdk`, `chef`, `auto_cpufreq`, `lutris`, `steam`, `multipass`, `electron_apps`).
- **`roles/desktop`**: Extensible DE dispatcher.
- **`roles/gnome`**: GNOME 46–50+ dconf defaults, GTK2/3/4 + Qt dark mode, Colloid icon theme + custom icons/aliases, `extensions.gnome.org` auto-versioned installer, local extensions (`silent-cycle-current-app@local`, `chrome-pwa-grouper@local`), custom keybindings, Wayland screenshot helpers (with GNOME 50 portal support) + Satty `v0.22.0` annotator.
- **`roles/cosmic`**: Pop!_OS 24.04+ & Fedora COSMIC Spin RON config management (top panel, dock toggle, auto-tiling toggle, dark mode, Colloid icons, custom shortcuts, Wayland screenshots + Satty).
- **`roles/vanillaos`**: Immutable ABRoot host play (`vanillaos_system.yml`), unprivileged user Flatpak + static CLI play (`vanillaos_user.yml`), and `apx` subsystem play (`vanillaos_containers.yml`).

## Quick Start

1. Copy the tracked defaults to your local gitignored vars file and customize toggles:
   ```sh
   cp vars/vars.example.yml vars/vars.yml
   ```
2. Run the unified bootstrapper (auto-detects mutable Linux, WSL2, or immutable Vanilla OS):
   ```sh
   ./run.sh
   ```

### Targeted Runs
```sh
# Dry-run with diff
./run.sh --check --diff

# Only run specific tags
./run.sh --tags "common,third_party"

# Explicit WSL2 profile
./run.sh --wsl

# Vanilla OS individual phases
./run.sh system
./run.sh user
./run.sh containers
```

## Validation & Testing

```sh
make lint         # yamllint + ansible-lint + syntax checks on all 5 playbooks
make test-fedora  # Molecule Podman test on Fedora
make test-ubuntu  # Molecule Podman test on Ubuntu 24.04
make test-rocky   # Molecule Podman test on Rocky Linux 9
```
