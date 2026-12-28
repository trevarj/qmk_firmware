printf '%s\n' \
    'Flashing ymdk/id75:trevarj. This is only for ymdk/id75, not idobao/id75.' \
    'Hold the rightmost of the three Space keys (right of center) to activate layer 2, then press the bottom-right End key.' \
    'Alternatively, hold the top-left key while plugging in the keyboard. This resets EEPROM.' \
    'Waiting for the MT.KEY bootloader volume. If it does not mount automatically, open MT.KEY in your file manager to mount it.'

attempts=30
for ((attempt = 1; attempt <= attempts; attempt++)); do
    if ! devices=$(lsblk --json --list --output LABEL,MAJ:MIN,MOUNTPOINTS) ||
       ! mounted=$(jq -c '.blockdevices[] | select(.label == "MT.KEY") | .["maj:min"] as $device | .mountpoints[]? // empty | [$device, .]' <<< "$devices"); then
        printf '%s\n' 'Could not inspect block devices for MT.KEY.' >&2
        exit 1
    fi
    if [[ -n "$mounted" ]]; then
        break
    fi
    if (( attempt < attempts )); then
        sleep 1
    fi
done

if [[ -z "$mounted" ]]; then
    printf '%s\n' 'Timed out waiting for a mounted MT.KEY volume. Enter the bootloader, mount MT.KEY in your file manager, and retry.' >&2
    exit 1
fi
if [[ "$mounted" == *$'\n'* ]]; then
    printf '%s\n' 'Found more than one mount labeled MT.KEY. Leave only the intended ID75 bootloader mounted and retry.' >&2
    exit 1
fi

mapfile -d '' -t volume < <(jq -j '.[] | ., "\u0000"' <<< "$mounted")
device=${volume[0]}
mountpoint=${volume[1]}
if ! cd -- "$mountpoint" ||
   ! current=$(findmnt --noheadings --raw --first-only --direction backward --mountpoint "$mountpoint" --output MAJ:MIN) ||
   [[ "$current" != "$device" ]]; then
    printf 'MT.KEY is no longer mounted at %s. Remount it and retry.\n' "$mountpoint" >&2
    exit 1
fi
if [[ ! -f INFO_UF2.TXT || ! -r INFO_UF2.TXT ]]; then
    printf 'Refusing to write to %s: no readable INFO_UF2.TXT bootloader marker.\n' "$mountpoint" >&2
    exit 1
fi

printf 'Writing %s to %s…\n' "${firmware##*/}" "$mountpoint"
if ! dd if="$firmware" of="./${firmware##*/}" bs=64K oflag=sync status=none; then
    printf '%s\n' 'Could not confirm the UF2 write. If the keyboard already rebooted, check it before retrying.' >&2
    exit 1
fi
printf '%s\n' 'UF2 write completed. The keyboard should reboot automatically.'
