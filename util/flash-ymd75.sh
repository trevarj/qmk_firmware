dfu=$(command -v dfu-programmer)
printf '%s\n' 'YMD75 rev3 only. Disconnect any other ATmega32U4 DFU devices.'
sudo -v
printf '%s\n' \
  'Enter DFU now: hold Fn (right of Space) and tap Esc. On the old keymap, use Space+Esc.' \
  'You can also hold the bottom-left Ctrl while plugging in. This resets saved QMK settings.' \
  'Waiting up to 60 seconds.'

for (( attempt = 0; attempt < 60; attempt++ )); do
  devices=$(lsusb -d 03eb:2ff4) || [[ $? == 1 ]]
  if [[ -z $devices ]]; then
    sleep 1
    continue
  fi
  if [[ $devices == *$'\n'* ]]; then
    printf 'Multiple ATmega32U4 DFU devices found. Nothing was flashed.\n' >&2
    exit 1
  fi
  read -r _ bus _ address _ <<< "$devices"
  target="atmega32u4:$((10#$bus)),$((10#${address%:}))"
  sudo -n "$dfu" "$target" get bootloader-version
  sudo -n "$dfu" "$target" erase
  sudo -n "$dfu" "$target" flash "$firmware"
  sudo -n "$dfu" "$target" launch
  exit 0
done

printf 'No ATmega32U4 DFU device found. Nothing was flashed.\n' >&2
exit 1
