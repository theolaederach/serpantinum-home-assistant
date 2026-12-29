# Home Assistant

Control your [Home Assistant](https://www.home-assistant.io) devices from the bar of [Serpantinum](https://github.com/ilyamiro/serpantinum).

- Tiles you pick yourself: lights, switches, covers, climate, media players, sensors, scenes, scripts, buttons and numbers
- Sliders for brightness, color temperature, position, volume and target temperature
- A chart of the last 24 hours when you click a sensor: a line, the consumption of each hour for an energy meter, or a timeline for a door or a motion sensor
- An optional confirmation, tile by tile
- In English and French

![Home Assistant](preview.png)

## Requirements

- Serpantinum 2.8.0 or newer
- `secret-tool` (package `libsecret` on Arch Linux, `libsecret-tools` on Debian and Ubuntu)
- A running keyring that offers the Secret Service standard. Use the one you have:
  - GNOME Keyring
  - KWallet
  - KeePassXC: turn on Settings, Secret Service Integration, then choose the group to share in the settings of your database

## Install

```sh
serpantinum plugin install theolaederach/serpantinum-home-assistant
```

The plugin is not in the marketplace yet, so Serpantinum asks you to confirm twice. To update it or remove it:

```sh
serpantinum plugin update theolaederach.home-assistant
serpantinum plugin remove theolaederach.home-assistant
```

Before you remove it, click Disconnect in its settings (the cog) to delete the token from your keyring.

## Set up

1. Add **Home Assistant** to the bar in Settings, Bar, and click it.
2. Type the address of your server. `192.168.1.10` means `http://192.168.1.10:8123`.
3. Paste a long-lived access token. Create it in Home Assistant, in your profile, under Security.
4. Click the pencil, then the plus, to add tiles.

A self-signed HTTPS certificate is refused.

## Privacy and permissions

| Permission | Why |
| --- | --- |
| Network | Talks to the Home Assistant server you typed, and to nothing else |
| Run commands | Runs `secret-tool` only, to keep the token in your keyring |

The token is never written to the settings or the log. Over plain `http://` it crosses your local network unencrypted, so use HTTPS on a network you do not trust. States are read every 2 seconds while the popup is open, and never while it is closed. The history of a sensor is read when you open its chart, then every minute while it is shown.

## Commands

```sh
serpantinum plugin popup theolaederach.home-assistant home toggle
serpantinum plugin ipc theolaederach.home-assistant status
serpantinum plugin ipc theolaederach.home-assistant refresh
serpantinum plugin ipc theolaederach.home-assistant toggle light.desk
```

`toggle` only works on your tiles, and refuses those that ask for a confirmation.

## Development

```sh
serpantinum plugin link .
/usr/lib/qt6/bin/qmltestrunner -input tests
python3 tests/mock_ha.py
```

`mock_ha.py` is a fake server on `http://127.0.0.1:8123`. Its token is `test-token`.

## License

[MIT](LICENSE). This plugin is not affiliated with Home Assistant.
