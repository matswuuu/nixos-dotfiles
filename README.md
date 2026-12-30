# nixos-dotfiles

My NixOS configuration

## Overview

| Component          | Choice                                                                  |
| ------------------ | ----------------------------------------------------------------------- |
| Bootloader         | systemd-boot                                                            |
| Login manager      | greetd                                       |
| Compositor         | [niri](https://github.com/YaLTeR/niri)                                  |
| Bar / shell        | [mtsw-bar](https://github.com/matswuuu/mtsw-bar) (Quickshell)           |
| App launcher       | wofi                                                                    |
| Screenshot tool    | [mtsw-shot](https://github.com/matswuuu/mtsw-shot)                      |
| Clipboard          | wl-clipboard + Clipman (self-hosted sync)                               |
| Wallpaper          | awww, mpvpaper                                                          |
| Terminal           | Alacritty
| Shell              | fish + Starship prompt                                                  |
| File manager       | Yazi                                                                    |
| Browser            | Firefox
| Theme              | Catppuccin Macchiato
| Cursor             | Numix cursor theme                                                      |
| Fetch              | fastfetch                                                               |
| System monitor     | btop                                                                    |
| Media player       | mpv, Feishin (Navidrome client)                                         |
| Chat               | Telegram, Vesktop (Discord)

## Install

Fresh install from the NixOS live ISO (partitions disks with btrfs, then runs `nixos-install`):

```sh
git clone https://github.com/matswuuu/nixos-dotfiles && cd nixos-dotfiles
sudo ./install.sh
```
