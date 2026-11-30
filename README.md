<p align="center"><img src="docs/icon.png" width="128" alt="QuadCast Light icon"></p>

# QuadCast Light

**Control the RGB lighting of the HyperX QuadCast 2 S microphone on macOS — no NGENUITY required.**

A tiny menu bar app plus a command-line tool (`qcrgb`). Native Swift + IOKit HID, no dependencies, universal binary (Apple Silicon and Intel), macOS 13+.

[Русская версия ниже ↓](#русский)

<p align="center"><img src="docs/screenshot.png" width="340" alt="QuadCast Light menu bar window"></p>

> Unofficial project. Not affiliated with, endorsed by, or supported by HP Inc. or HyperX.
> HyperX and QuadCast are trademarks of HP Inc.

## Features

- 8 modes: **off**, **solid color**, **top/bottom** (two zones), **breathing**, **blink**, **color cycle** (custom palette up to 8 colors), **rainbow**, **wave** (per-LED rainbow)
- Brightness and animation speed
- Color picker, presets, HEX input
- Hand control back to the firmware's default animation with one switch
- Launch at login, settings are remembered
- `qcrgb` CLI for scripts, Shortcuts, hotkeys — talks to the running app or works standalone

## Supported devices

| Device | USB ID | Status |
|---|---|---|
| HyperX QuadCast 2 S (HXMI231) | `03f0:02b5` (lighting controller) | ✅ tested |

Other QuadCast models use different protocols and are not supported by this app — see [QuadcastRGB](https://github.com/Ors1mer/QuadcastRGB) for the QuadCast S / DuoCast.

## Install

### Homebrew (recommended)

```sh
brew install --cask it-healer/tap/quadcast-light
```

This installs the app to `/Applications` and puts `qcrgb` on your `PATH`.
Then launch **QuadCast Light**, allow **Input Monitoring** (step 5 below) and reopen the app.
Update with `brew upgrade --cask quadcast-light`.

### Manual

1. Download `QuadCastLight-…-macos-universal.zip` from [Releases](../../releases) and unzip it.
2. Move **QuadCast Light.app** to `/Applications`.
3. The app is not notarized by Apple, so remove the download quarantine once:
   ```sh
   xattr -dr com.apple.quarantine "/Applications/QuadCast Light.app"
   ```
   (or right-click the app → **Open** → **Open**).
4. Launch it. A microphone icon appears in the menu bar.
5. Allow **Input Monitoring**: *System Settings → Privacy & Security → Input Monitoring → QuadCast Light*, then quit the app (the **Quit** button) and open it again.
   macOS requires this because the mic's lighting controller presents itself as a HID “mouse” device.

Optional (manual install only) — put the CLI on your `PATH`:

```sh
sudo ln -sf "/Applications/QuadCast Light.app/Contents/MacOS/qcrgb" /usr/local/bin/qcrgb
```

### Build from source

Requires Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/it-healer/quadcast-light.git
cd quadcast-light
./build.sh            # → dist/QuadCast Light.app, dist/qcrgb, dist/*.zip
```

Rebuilt apps are ad-hoc signed, so macOS will ask for Input Monitoring again after each rebuild.

## CLI

```sh
qcrgb solid "#ff0080"              # one color
qcrgb dual red blue -b 60          # top red, bottom blue, 60% brightness
qcrgb breathing cyan -s 0.5        # slow breathing
qcrgb cycle red orange purple      # smooth color cycle
qcrgb rainbow -s 2
qcrgb wave
qcrgb off                          # lights off
qcrgb release                      # give control back to the firmware animation
qcrgb status                       # current app settings
qcrgb --help
```

Colors: `#rrggbb`, `rrggbb`, `rgb`, or names `red green blue white yellow orange purple pink cyan magenta`.

If the app is running, `qcrgb` sends the command to it. Otherwise it drives the mic itself until Ctrl+C
(`-f` forces standalone mode, `-t 10` stops after 10 seconds). Standalone mode needs Input Monitoring for your terminal app.

## Important: the app must keep running

The QuadCast 2 S firmware restores its own default animation if it does not receive a new frame roughly every 300 ms.
There is no “save to device” command, so the lighting is controlled while QuadCast Light (or `qcrgb`) is running.
Enable **Launch at login** to keep your colors permanently. CPU usage is negligible.

## Polar patterns

The QuadCast 2 S has four polar patterns (cardioid, stereo, omnidirectional, bidirectional).
They **cannot be switched from software** on macOS: the firmware exposes no such control to the OS, NGENUITY's protocol for it is not public,
and changing the pattern with the knob produces no HID events (verified with `qcrgb sniff`).
Switch manually: hold the knob for ~2 s, turn it, press to confirm. The app shows a short guide.

If you have Windows + NGENUITY and can capture USB traffic (USBPcap/Wireshark) while switching patterns, please open an issue — that would make software switching possible.

## Protocol

Lighting controller `03f0:02b5`, HID interface with vendor collection `0xFF13/0xFF00`, 64-byte output reports (byte 0 = report ID):

| Packet | Meaning |
|---|---|
| `10 01` | take control / init (reply `11 01 …`) |
| `44 01 06` | start of a frame with 6 groups |
| `44 02 <g> 00` + 20 × `RR GG BB` | LED data for group `g` (0–1 = top, 2–5 = bottom) |

Every packet is acknowledged with an input report (`ff 01 …`). Frames must be repeated at least every ~300 ms.
No delay between group packets is needed, so animations are smooth.

`qcrgb sniff` prints all incoming HID reports from the mic — useful for research.

## Credits

Protocol research builds on [mscno/QuadcastRGB2S](https://github.com/mscno/QuadcastRGB2S),
[j-muell/QuadcastRGB2S](https://github.com/j-muell/QuadcastRGB2S) and
[Ors1mer/QuadcastRGB](https://github.com/Ors1mer/QuadcastRGB). Thank you!

## License

[MIT](LICENSE)

---

<a id="русский"></a>

# QuadCast Light (русский)

**Управление RGB-подсветкой микрофона HyperX QuadCast 2 S на macOS — без NGENUITY.**

Приложение в строке меню и утилита командной строки `qcrgb`. Swift + IOKit HID, без зависимостей, универсальная сборка (Apple Silicon и Intel), macOS 13+.

<p align="center"><img src="docs/screenshot.png" width="340" alt="Окно QuadCast Light"></p>

> Неофициальный проект, не связан с HP Inc. и HyperX. HyperX и QuadCast — торговые марки HP Inc.

## Возможности

- 8 режимов: **выкл**, **цвет**, **верх/низ**, **дыхание**, **мигание**, **смена цветов** (своя палитра до 8 цветов), **радуга**, **волна**
- Яркость и скорость анимации
- Выбор цвета, готовые цвета, ввод HEX
- Один переключатель возвращает стандартную анимацию прошивки
- Запуск при входе в систему, настройки сохраняются
- CLI `qcrgb` для скриптов, «Быстрых команд» и горячих клавиш

## Установка

### Homebrew (рекомендуется)

```sh
brew install --cask it-healer/tap/quadcast-light
```

Приложение встанет в «Программы», а `qcrgb` — в `PATH`. Затем запустите **QuadCast Light**, разрешите **Мониторинг ввода** (шаг 5 ниже) и перезапустите приложение. Обновление: `brew upgrade --cask quadcast-light`.

### Вручную

1. Скачайте `QuadCastLight-…-macos-universal.zip` из [Releases](../../releases) и распакуйте.
2. Перенесите **QuadCast Light.app** в «Программы».
3. Приложение не нотаризовано Apple, поэтому один раз снимите карантин:
   ```sh
   xattr -dr com.apple.quarantine "/Applications/QuadCast Light.app"
   ```
   (или правый клик по приложению → **Открыть** → **Открыть**).
4. Запустите — в строке меню появится иконка микрофона.
5. Разрешите **Мониторинг ввода**: *Системные настройки → Конфиденциальность и безопасность → Мониторинг ввода → QuadCast Light*, затем выйдите из приложения кнопкой **Выйти** и откройте снова.

CLI в `PATH` (только для ручной установки):

```sh
sudo ln -sf "/Applications/QuadCast Light.app/Contents/MacOS/qcrgb" /usr/local/bin/qcrgb
```

Сборка из исходников: `./build.sh` (нужны Xcode Command Line Tools).

## Командная строка

```sh
qcrgb solid "#ff0080"
qcrgb dual red blue -b 60
qcrgb cycle red orange purple -s 0.5
qcrgb rainbow -s 2
qcrgb off
qcrgb release      # вернуть анимацию прошивки
qcrgb status
```

Если приложение запущено, команда передаётся ему; иначе `qcrgb` сам держит подсветку до Ctrl+C.

## Важно: приложение должно быть запущено

Прошивка возвращает стандартную анимацию, если кадры не приходят примерно раз в 300 мс, а команды «сохранить в микрофон» нет.
Включите **Запускать при входе в систему**, чтобы цвета держались постоянно.

## Диаграммы направленности

Четыре диаграммы (кардиоида, стерео, всенаправленная, восьмёрка) **программно не переключаются**: прошивка не даёт macOS такой команды,
протокол NGENUITY не опубликован, а смена диаграммы ручкой не отправляет HID-событий.
Вручную: зажать ручку ~2 с, повернуть, нажать. Если у вас есть Windows с NGENUITY и вы можете записать USB-трафик при переключении — откройте issue.

## Лицензия

[MIT](LICENSE)
