# Bluetooth on the NixOS laptop

## AirPods and automatic profile switching

WirePlumber selects the audio profile based on whether an app uses the
AirPods microphone.

| Microphone use                             | AirPods playback                      |
| ------------------------------------------ | ------------------------------------- |
| No app uses the AirPods microphone         | High-quality stereo (A2DP)            |
| An app opens the AirPods microphone        | Lower-quality headset audio (HSP/HFP) |
| The last app closes the AirPods microphone | Stereo resumes after a few seconds    |

To keep stereo playback during a call, select the laptop microphone as the
input in the call app. Keep the AirPods as the output. Click the volume icon
in Waybar to change the input for an active app in `pavucontrol`.

### Check the active profile

1. Select the AirPods as the default output.
2. Run these commands.

   ```bash
   wpctl settings bluetooth.autoswitch-to-headset-profile
   wpctl inspect @DEFAULT_AUDIO_SINK@ | grep -E 'node.description|api\.bluez5\.(profile|codec)'
   ```

3. Check that the setting shows `Value: true` and the description names the
   AirPods. During music playback, expect `a2dp-sink`. The tested AirPods Pro
   used the AAC codec.
4. Open the AirPods microphone in a call app. Run the second command again.
   Expect `headset-head-unit`.
5. Close the microphone stream. Wait a few seconds and check for `a2dp-sink`
   again. Muting the microphone can leave the stream open.

## Connect a device

1. Press `Super+B` if Bluetooth is off.
2. Click the Bluetooth icon in Waybar to open `blueman-manager`.
3. Put the device in pairing mode. Search for it in Blueman.
4. Select the device and choose **Pair**, **Trust**, then **Connect**.

Waybar shows the connected device and its battery level when available.
Hover over the Bluetooth icon to see all connected devices. Hyprland starts
`blueman-applet` in the system tray for quick access to connections.

## Apply configuration changes

[`modules/laptop.nix`](modules/laptop.nix) enables Bluetooth at boot and
configures Blueman and WirePlumber. Keep `a2dp_sink` and `a2dp_source` in
`bluez5.roles` alongside the HSP and HFP roles. Automatic switching needs
both stereo and headset profiles.

Run `rebuild` from the repository root on the laptop, or run the full command.

```bash
sudo nixos-rebuild switch --flake '.?submodules=1#nixos'
```

## Troubleshooting

### Music stays in headset mode

1. Run `wpctl status`. Check **Audio → Streams** for apps that still use
   the AirPods microphone. Close those streams or select the laptop microphone.
2. Open **Configuration** in `pavucontrol`. Check whether the AirPods offer
   an A2DP profile.
3. If only headset profiles appear after a rebuild, pause playback and run
   `systemctl --user restart wireplumber`. This briefly interrupts audio.
4. Reconnect the AirPods if necessary. Check the active profile again.

### Bluetooth does not work

Check the service with `systemctl status bluetooth`. If you need to restart
it, run `sudo systemctl restart bluetooth`. This disconnects all Bluetooth
devices.

### The tray applet is missing

Run `blueman-applet &` to start the applet. You can also open
`blueman-manager` directly from Waybar.
