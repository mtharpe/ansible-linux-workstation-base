#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

BOXES_DATA="$HOME/.var/app/org.gnome.Boxes/data/gnome-boxes/images"
CACHE_DIR="$BOXES_DATA/ws-cache"
WORK_DIR="$BOXES_DATA/ws-test"
SSH_KEY="$WORK_DIR/ws_test_ed25519"

mkdir -p "$CACHE_DIR" "$WORK_DIR"

# Flatpak GNOME Boxes wrapper
boxes_exec() {
  flatpak run --command="$1" org.gnome.Boxes "${@:2}"
}

declare -A IMAGE_URLS=(
  [fedora-43]="https://download.fedoraproject.org/pub/fedora/linux/releases/43/Cloud/x86_64/images/Fedora-Cloud-Base-Generic-43-1.6.x86_64.qcow2"
  [ubuntu-24]="https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img"
  [ubuntu-26]="https://cloud-images.ubuntu.com/resolute/current/resolute-server-cloudimg-amd64.img"
  [debian-12]="https://cloud.debian.org/images/cloud/bookworm/latest/debian-12-generic-amd64.qcow2"
  [debian-13]="https://cloud.debian.org/images/cloud/trixie/latest/debian-13-genericcloud-amd64.qcow2"
  [rocky-9]="https://dl.rockylinux.org/pub/rocky/9/images/x86_64/Rocky-9-GenericCloud-Base.latest.x86_64.qcow2"
  [rocky-10]="https://dl.rockylinux.org/pub/rocky/10/images/x86_64/Rocky-10-GenericCloud-Base.latest.x86_64.qcow2"
  [arch]="https://geo.mirror.pkgbuild.com/images/latest/Arch-Linux-x86_64-cloudimg.qcow2"
)

declare -A SSH_PORTS=(
  [fedora-43]=2243
  [ubuntu-24]=2224
  [ubuntu-26]=2226
  [debian-12]=2212
  [debian-13]=2213
  [rocky-9]=2209
  [rocky-10]=2210
  [arch]=2299
)

ensure_ssh_key() {
  if [[ ! -f "$SSH_KEY" ]]; then
    ssh-keygen -t ed25519 -N "" -f "$SSH_KEY" -C "ws-boxes-test" >/dev/null
  fi
}

download_image() {
  local target="$1"
  local url="${IMAGE_URLS[$target]:-}"
  if [[ -z "$url" ]]; then
    echo "Unknown target: $target" >&2
    echo "Valid targets: ${!IMAGE_URLS[*]}" >&2
    exit 1
  fi
  local dest="$CACHE_DIR/${target}.qcow2"
  if [[ ! -f "$dest" ]]; then
    echo "==> Downloading $target cloud image..."
    curl -fL --progress-bar "$url" -o "${dest}.part"
    mv "${dest}.part" "$dest"
  else
    echo "==> Using cached image: $dest"
  fi
}

make_seed_iso() {
  local target="$1"
  local vm_name="ws-test-${target}"
  local seed_dir="$WORK_DIR/${target}-seed"
  local seed_iso="$WORK_DIR/${target}-seed.iso"
  local pubkey
  pubkey="$(cat "${SSH_KEY}.pub")"

  rm -rf "$seed_dir"
  mkdir -p "$seed_dir"

  cat > "$seed_dir/meta-data" <<EOF
instance-id: ${vm_name}
local-hostname: ${vm_name}
EOF

  cat > "$seed_dir/user-data" <<EOF
#cloud-config
users:
  - name: tharpem
    sudo: ALL=(ALL) NOPASSWD:ALL
    shell: /bin/bash
    lock_passwd: false
    plain_text_passwd: workstation
    ssh_authorized_keys:
      - ${pubkey}
ssh_pwauth: true
runcmd:
  - [ sh, -c, "command -v python3 >/dev/null 2>&1 || (command -v dnf >/dev/null 2>&1 && dnf install -y python3) || (command -v apt-get >/dev/null 2>&1 && apt-get update && apt-get install -y python3) || (command -v pacman >/dev/null 2>&1 && pacman -Sy --noconfirm python)" ]
EOF

  boxes_exec genisoimage -output "$seed_iso" -volid cidata -joliet -rock "$seed_dir/user-data" "$seed_dir/meta-data" >/dev/null 2>&1
}

create_vm() {
  local target="$1"
  local vm_name="ws-test-${target}"
  local port="${SSH_PORTS[$target]}"
  local base_img="$CACHE_DIR/${target}.qcow2"
  local disk_img="$WORK_DIR/${target}.qcow2"
  local seed_iso="$WORK_DIR/${target}-seed.iso"
  local xml_file="$WORK_DIR/${target}.xml"

  ensure_ssh_key
  download_image "$target"

  # Destroy any previous run of this target
  if boxes_exec virsh -c qemu:///session dominfo "$vm_name" >/dev/null 2>&1; then
    boxes_exec virsh -c qemu:///session destroy "$vm_name" >/dev/null 2>&1 || true
    boxes_exec virsh -c qemu:///session undefine "$vm_name" --nvram >/dev/null 2>&1 || \
      boxes_exec virsh -c qemu:///session undefine "$vm_name" >/dev/null 2>&1 || true
  fi

  rm -f "$disk_img" "$seed_iso"
  boxes_exec qemu-img create -f qcow2 -F qcow2 -b "$base_img" "$disk_img" 30G >/dev/null
  make_seed_iso "$target"

  cat > "$xml_file" <<EOF
<domain type='kvm' xmlns:qemu='http://libvirt.org/schemas/domain/qemu/1.0'>
  <name>${vm_name}</name>
  <title>WS Test: ${target}</title>
  <memory unit='MiB'>4096</memory>
  <vcpu placement='static'>4</vcpu>
  <os>
    <type arch='x86_64' machine='q35'>hvm</type>
    <boot dev='hd'/>
  </os>
  <features>
    <acpi/>
    <apic/>
  </features>
  <cpu mode='host-passthrough'/>
  <clock offset='utc'/>
  <devices>
    <emulator>/app/bin/qemu-system-x86_64</emulator>
    <disk type='file' device='disk'>
      <driver name='qemu' type='qcow2'/>
      <source file='${disk_img}'/>
      <target dev='vda' bus='virtio'/>
    </disk>
    <disk type='file' device='cdrom'>
      <driver name='qemu' type='raw'/>
      <source file='${seed_iso}'/>
      <target dev='sda' bus='sata'/>
      <readonly/>
    </disk>
    <serial type='pty'>
      <target port='0'/>
    </serial>
    <console type='pty'>
      <target type='serial' port='0'/>
    </console>
    <graphics type='spice' autoport='yes'/>
    <video>
      <model type='virtio'/>
    </video>
  </devices>
  <qemu:commandline>
    <qemu:arg value='-netdev'/>
    <qemu:arg value='user,id=wsnet0,hostfwd=tcp:127.0.0.1:${port}-:22'/>
    <qemu:arg value='-device'/>
    <qemu:arg value='virtio-net-pci,netdev=wsnet0,addr=0x10'/>
  </qemu:commandline>
</domain>
EOF

  boxes_exec virsh -c qemu:///session define "$xml_file" >/dev/null
  boxes_exec virsh -c qemu:///session start "$vm_name" >/dev/null
  echo "==> Started GNOME Boxes VM '${vm_name}' (SSH on 127.0.0.1:${port})"
}

wait_for_ssh() {
  local target="$1"
  local port="${SSH_PORTS[$target]}"
  echo -n "==> Waiting for SSH on 127.0.0.1:${port}"
  for _ in $(seq 1 60); do
    if ssh -i "$SSH_KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
       -o ConnectTimeout=3 -o BatchMode=yes -p "$port" tharpem@127.0.0.1 "echo ready" >/dev/null 2>&1; then
      echo " ready!"
      return 0
    fi
    echo -n "."
    sleep 2
  done
  echo " TIMED OUT!" >&2
  return 1
}

run_ansible() {
  local target="$1"
  shift || true
  local full_mode=false
  if [[ "${1:-}" == "--full" ]]; then
    full_mode=true
    shift || true
  fi
  local port="${SSH_PORTS[$target]}"
  local inv_file="$WORK_DIR/${target}.ini"
  cat > "$inv_file" <<EOF
[workstation]
ws-test-${target} ansible_host=127.0.0.1 ansible_port=${port} ansible_user=tharpem ansible_ssh_private_key_file=${SSH_KEY} ansible_ssh_common_args='-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null'
EOF

  echo "==> Running setup_workstation.yml against ws-test-${target} (full=${full_mode})..."
  cd "$REPO_DIR"
  if [[ "$full_mode" == "true" ]]; then
    ansible-playbook -i "$inv_file" setup_workstation.yml \
      -e "local_user=tharpem" \
      -e "enable_sshd=true" \
      -e "desktop_environment=gnome" \
      "$@"
  else
    ansible-playbook -i "$inv_file" setup_workstation.yml \
      -e "local_user=tharpem" \
      -e "enable_sshd=true" \
      -e "install_desktop_extras=false" \
      -e "desktop_environment=none" \
      -e "install_printers=false" \
      -e "install_chrome=false" \
      -e "install_vscode=false" \
      -e "install_slack=false" \
      -e "install_zoom=false" \
      -e "install_cider=false" \
      -e "install_claude=false" \
      -e "install_claude_desktop=false" \
      -e "install_twingate=false" \
      -e "install_1password=false" \
      "$@"
  fi
}

destroy_vm() {
  local target="$1"
  if [[ "$target" == "all" ]]; then
    for t in "${!IMAGE_URLS[@]}"; do
      destroy_vm "$t" || true
    done
    return 0
  fi
  local vm_name="ws-test-${target}"
  if boxes_exec virsh -c qemu:///session dominfo "$vm_name" >/dev/null 2>&1; then
    boxes_exec virsh -c qemu:///session destroy "$vm_name" >/dev/null 2>&1 || true
    boxes_exec virsh -c qemu:///session undefine "$vm_name" --nvram >/dev/null 2>&1 || \
      boxes_exec virsh -c qemu:///session undefine "$vm_name" >/dev/null 2>&1 || true
    echo "==> Destroyed $vm_name"
  fi
  rm -f "$WORK_DIR/${target}.qcow2" "$WORK_DIR/${target}-seed.iso" "$WORK_DIR/${target}.xml" "$WORK_DIR/${target}.ini"
}

iso_create() {
  local name="$1"
  local iso_path="$2"
  local ssh_port="${3:-2234}"
  local vm_name="ws-iso-${name}"
  local disk_img="$WORK_DIR/${vm_name}.qcow2"
  local xml_file="$WORK_DIR/${vm_name}.xml"

  if [[ ! -f "$iso_path" ]]; then
    echo "ISO not found: $iso_path" >&2
    exit 1
  fi
  local local_iso
  local_iso="$CACHE_DIR/$(basename "$iso_path")"
  if [[ "$iso_path" != "$local_iso" && ! -f "$local_iso" ]]; then
    cp "$iso_path" "$local_iso"
  fi

  if boxes_exec virsh -c qemu:///session dominfo "$vm_name" >/dev/null 2>&1; then
    boxes_exec virsh -c qemu:///session destroy "$vm_name" >/dev/null 2>&1 || true
    boxes_exec virsh -c qemu:///session undefine "$vm_name" --nvram >/dev/null 2>&1 || \
      boxes_exec virsh -c qemu:///session undefine "$vm_name" >/dev/null 2>&1 || true
  fi

  rm -f "$disk_img"
  boxes_exec qemu-img create -f qcow2 "$disk_img" 60G >/dev/null
  cat > "$xml_file" <<EOF
<domain type='kvm' xmlns:qemu='http://libvirt.org/schemas/domain/qemu/1.0'>
  <name>${vm_name}</name>
  <title>WS Desktop ISO: ${name}</title>
  <memory unit='MiB'>4096</memory>
  <vcpu placement='static'>4</vcpu>
  <os firmware='efi'>
    <type arch='x86_64' machine='q35'>hvm</type>
    <boot dev='cdrom'/>
    <boot dev='hd'/>
  </os>
  <features>
    <acpi/>
    <apic/>
  </features>
  <cpu mode='host-passthrough'/>
  <clock offset='utc'/>
  <devices>
    <emulator>/app/bin/qemu-system-x86_64</emulator>
    <disk type='file' device='disk'>
      <driver name='qemu' type='qcow2'/>
      <source file='${disk_img}'/>
      <target dev='vda' bus='virtio'/>
    </disk>
    <disk type='file' device='cdrom'>
      <driver name='qemu' type='raw'/>
      <source file='${local_iso}'/>
      <target dev='sda' bus='sata'/>
      <readonly/>
    </disk>
    <graphics type='spice' autoport='yes'/>
    <video>
      <model type='virtio'/>
    </video>
  </devices>
  <qemu:commandline>
    <qemu:arg value='-netdev'/>
    <qemu:arg value='user,id=wsnet0,hostfwd=tcp:127.0.0.1:${ssh_port}-:22'/>
    <qemu:arg value='-device'/>
    <qemu:arg value='virtio-net-pci,netdev=wsnet0,addr=0x10'/>
  </qemu:commandline>
</domain>
EOF
  boxes_exec virsh -c qemu:///session define "$xml_file" >/dev/null
  echo "==> Registered '${vm_name}' in GNOME Boxes (SSH forwarded on 127.0.0.1:${ssh_port})!"
}

CMD="${1:-help}"
shift || true

case "$CMD" in
  create)
    create_vm "$1"
    wait_for_ssh "$1"
    ;;
  run)
    TARGET="$1"
    shift || true
    run_ansible "$TARGET" "$@"
    ;;
  test)
    TARGET="$1"
    shift || true
    create_vm "$TARGET"
    wait_for_ssh "$TARGET"
    run_ansible "$TARGET" "$@"
    ;;
  destroy)
    destroy_vm "${1:-all}"
    ;;
  list)
    boxes_exec virsh -c qemu:///session list --all
    ;;
  iso-create)
    iso_create "$1" "$2" "${3:-2234}"
    ;;
  *)
    cat <<EOF
Usage: ./scripts/boxes-test.sh <command> [args]

Commands:
  test <target> [ansible args]    Create GNOME Boxes VM, wait for SSH, run Ansible playbook
  create <target>                 Create & boot GNOME Boxes VM and wait for SSH
  run <target> [ansible args]     Run Ansible playbook against an existing test VM
  destroy <target|all>            Stop and remove test VM(s)
  list                            List all GNOME Boxes VMs
  iso-create <name> <iso-path>    Register a Desktop ISO VM in GNOME Boxes for GUI install

Cloud targets:
  fedora-43, ubuntu-24, ubuntu-26, debian-12, debian-13, rocky-9, rocky-10, arch
EOF
    ;;
esac
