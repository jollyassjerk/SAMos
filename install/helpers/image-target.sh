# Image builds and the hardware setup they defer to the machine's first boot.
# Sourced by samos-apply-hardware and samos-provision-hardware; no shebang.
#
# An image is built away from the machine it will run on, so hardware setup
# during the build would describe the builder, not the target. The builder
# declares the build in a root-owned manifest before it runs
# samos-apply-system in the image root:
#
#   /var/lib/omarchy/image/target
#     format=1
#     platform=x86|aarch64|aarch64-apple|aarch64-qualcomm|aarch64-n1x|aarch64-gb10
#     profile=desktop|cloud   (optional; defaults to desktop)
#
# While it exists, samos-apply-hardware queues each hardware leaf in
# /var/lib/omarchy/image/deferred-steps instead of running it, and arms
# samos-provision-hardware.service. Cloud images (profile=cloud) skip the
# desktop/laptop hardware leaves and arm samos-provision-hardware.service with
# an empty queue so first boot retires the manifest and creates the instance's
# own pacman keyring. On the machine's first boot that service, or the
# platform's own first boot, retires the manifest (to target.booted) and runs
# the queue on the real hardware. Unknown manifest keys are ignored so the
# format can grow.
#
# An image carries no pacman master key of its own, or every machine flashed
# from it would share one: where install finalization would make the keyring
# (install/post-install/pacman.sh), a build requests it in
# /var/lib/omarchy/image/pacman-keyring instead, and the first boot makes it
# before any deferred step runs.
#
# The manifest is also the only source of the image's platform: until that boot,
# samos-hw-platform reports its platform instead of the build host's, so the
# initramfs, services and packages the build sets up are the target's. It reads
# the manifest by the same rules as samos_image_read_manifest below.
#
# Root always uses the fixed paths. Only a non-root test may move them under
# SAMOS_IMAGE_ROOT, so no environment variable can make a live system defer,
# skip or replay its hardware setup.

samos_image_init() {
  if (( EUID == 0 )); then
    samos_image_root=""
  elif [[ -n ${SAMOS_IMAGE_ROOT:-} ]]; then
    samos_image_root=$SAMOS_IMAGE_ROOT
  else
    echo "Error: image setup state is root-owned; run as root" >&2
    return 1
  fi

  samos_image_dir=$samos_image_root/var/lib/omarchy/image
  samos_image_manifest=$samos_image_dir/target
  samos_image_queue=$samos_image_dir/deferred-steps
  samos_image_initramfs_baseline=$samos_image_dir/initramfs-inputs
  samos_image_boot_rebuild=$samos_image_dir/boot-rebuild
  samos_image_keyring_request=$samos_image_dir/pacman-keyring
  samos_image_unit=samos-provision-hardware.service
  samos_image_systemd_dir=$samos_image_root/etc/systemd/system
}

# Owned by whoever runs this (root on a live system), not a symlink, and not
# writable by anyone else.
samos_image_trusted() {
  local path=$1 owner mode

  [[ -e $path && ! -L $path ]] || return 1
  read -r owner mode < <(stat -c '%u %a' -- "$path") || return 1
  (( owner == EUID && (8#$mode & 8#022) == 0 ))
}

samos_image_manifest_present() {
  [[ -e $samos_image_manifest || -L $samos_image_manifest ]]
}

# Sets samos_image_platform and samos_image_profile, or fails without
# guessing whether this is a build.
samos_image_read_manifest() {
  local line key value format="" platform="" profile="desktop"

  if [[ ! -d $samos_image_dir || ! -f $samos_image_manifest ]] || ! samos_image_trusted "$samos_image_dir" ||
    ! samos_image_trusted "$samos_image_manifest"; then
    echo "Error: $samos_image_manifest is not a root-owned regular file" >&2
    return 1
  fi

  while IFS= read -r line || [[ -n $line ]]; do
    [[ -n $line && $line != \#* ]] || continue
    if [[ $line != *=* ]]; then
      echo "Error: $samos_image_manifest is malformed: $line" >&2
      return 1
    fi
    key=${line%%=*}
    value=${line#*=}
    case $key in
      format) format=$value ;;
      platform) platform=$value ;;
      profile) profile=$value ;;
    esac
  done <"$samos_image_manifest"

  if [[ $format != "1" ]]; then
    echo "Error: $samos_image_manifest is not format=1" >&2
    return 1
  fi
  # Builders written before the platform names settled say apple-silicon,
  # generic-aarch64, generic or qualcomm (as samos-hw-platform reads them too).
  case $platform in
    apple-silicon) platform=aarch64-apple ;;
    generic-aarch64) platform=aarch64 ;;
    generic) platform=x86 ;;
    qualcomm) platform=aarch64-qualcomm ;;
  esac
  case $platform in
    x86 | aarch64 | aarch64-apple | aarch64-qualcomm | aarch64-n1x | aarch64-gb10) ;;
    *)
      echo "Error: $samos_image_manifest names no known platform: ${platform:-none}" >&2
      return 1
      ;;
  esac
  case $profile in
    desktop | cloud) ;;
    *)
      echo "Error: $samos_image_manifest names no known profile: ${profile:-none}" >&2
      return 1
      ;;
  esac

  samos_image_platform=$platform
  samos_image_profile=$profile
}

# True when this root is a cloud image build (manifest profile=cloud) or a
# booted cloud instance (/etc/samos/profile contains "cloud"). A malformed
# manifest aborts rather than falling back to desktop behaviour.
samos_image_is_cloud() {
  samos_image_init || return 1
  if samos_image_manifest_present; then
    samos_image_read_manifest || exit 1
    [[ $samos_image_profile == "cloud" ]]
  else
    [[ -f $samos_image_root/etc/samos/profile && $(<"$samos_image_root/etc/samos/profile") == "cloud" ]]
  fi
}

# Holds the image state still for the rest of the caller, so hardware setup and
# a first-boot run never overlap or decide from a manifest the other retires.
# A machine that was never an image has no state and nothing to lock.
samos_image_lock() {
  [[ -e $samos_image_dir || -L $samos_image_dir ]] || return 0
  if [[ ! -d $samos_image_dir ]] || ! samos_image_trusted "$samos_image_dir"; then
    echo "Error: $samos_image_dir is not a root-owned directory" >&2
    return 1
  fi
  exec {samos_image_lock_fd}>>"$samos_image_dir/lock" || return 1
  flock "$samos_image_lock_fd"
}

samos_image_write_queue() {
  local tmp

  tmp=$(mktemp "$samos_image_dir/.deferred-steps.XXXXXX") || return 1
  if (( $# )); then
    printf '%s\n' "$@" >"$tmp" || { rm -f "$tmp"; return 1; }
  fi
  chmod 0644 "$tmp" && mv -f "$tmp" "$samos_image_queue"
}

# Queue every leaf install/hardware/all.sh would run, in its order, running
# none of them, then arm the first-boot service. Cloud images skip the desktop
# and laptop hardware leaves and write an empty queue, still arming the
# first-boot service to retire the manifest and generate the pacman keyring.
# Rerunning rewrites the same queue.
samos_image_defer_hardware() {
  local listing
  local -a steps=()

  if [[ ${samos_image_profile:-desktop} != "cloud" ]]; then
    listing=$(
      run_logged() {
        [[ $1 == "$SAMOS_INSTALL"/hardware/*.sh && $1 != *..* ]] || {
          echo "Error: cannot defer a step outside the hardware setup: $1" >&2
          exit 1
        }
        printf 'install/%s\n' "${1#"$SAMOS_INSTALL"/}"
      }
      source "$SAMOS_INSTALL/hardware/all.sh"
    ) || return 1

    [[ -z $listing ]] || mapfile -t steps <<<"$listing"
  fi

  samos_image_write_queue "${steps[@]}" || return 1

  install -d -m 0755 "$samos_image_systemd_dir/multi-user.target.wants" &&
    install -m 0644 "$SAMOS_INSTALL/provisioning/$samos_image_unit" "$samos_image_systemd_dir/$samos_image_unit" &&
    ln -sfn "/etc/systemd/system/$samos_image_unit" "$samos_image_systemd_dir/multi-user.target.wants/$samos_image_unit" ||
    return 1

  echo "Image build for $samos_image_platform (${samos_image_profile:-desktop}): deferred ${#steps[@]} hardware steps to first boot"
}
