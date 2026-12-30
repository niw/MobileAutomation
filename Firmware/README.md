Firmware
========

A firmware for RP2040 boards that implements USB MIDI and HID composite
device. Supports the Raspberry Pi Pico and the Waveshare RP2040-One.

It implements the following USB devices, each for its own purpose.

- MIDI device for communicating between controller client applications.
- HID Keyboard and Mouse to control the iOS device.
- HID Braille Display to read the device screen items via VoiceOver and control the iOS device.


Build
-----

Source the following or similar script to set environment variables.

```bash
export PICO_SDK_PATH="/path/to/raspberrypi/pico-sdk"
export PATH="/path/to/arm-gnu-toolchain/bin:$PATH"
```

Then, run build by using cmake.

```bash
make build

# Write a firmware file to the board in BOOTSEL mode.
make write
```


Board selection
---------------

The target board is selected with the `BOARD` variable, which is passed
through to the Pico SDK as `PICO_BOARD`. It defaults to `pico`.

```bash
# Raspberry Pi Pico (default)
make build

# Waveshare RP2040-One
make build BOARD=waveshare_rp2040_one
make write BOARD=waveshare_rp2040_one
```

The only hardware difference this firmware cares about is the on-board status
LED: the Pico has a single green GPIO LED, while the RP2040-One has a WS2812
RGB LED. The firmware drives whichever is present automatically via the Pico
SDK's `pico_status_led` library, so no source changes are needed. Only the
RP2040-One shows colors.


Build flags
-----------

Each HID role can be toggled at build time. MIDI is always enabled.

- `ENABLE_KEYBOARD`       — HID Keyboard interface (default `ON`)
- `ENABLE_MOUSE`          — HID Mouse interface (default `OFF`)
- `ENABLE_ABSOLUTE_MOUSE` — HID Absolute Mouse interface (default `ON`)
- `ENABLE_BRAILLE`        — HID Braille Display interface (default `OFF`)

To build a subset, delete the existing build directory and invoke
`cmake` directly with the flags:

```bash
make clean
cmake -B cmake-build-debug -G Ninja -DCMAKE_BUILD_TYPE=Debug \
    -DENABLE_KEYBOARD=ON -DENABLE_MOUSE=OFF \
    -DENABLE_ABSOLUTE_MOUSE=ON -DENABLE_BRAILLE=ON
cmake --build cmake-build-debug
```

Disabling a role removes the corresponding USB interface, endpoint, and
HID report descriptor from the device. The MIDI channel that drives that
role is silently ignored.

Each role is driven by a fixed MIDI channel (unaffected by which roles are
enabled):

| Channel | Role           |
|--------:|----------------|
| 0       | Keyboard       |
| 1       | Mouse          |
| 2       | Absolute Mouse |
| 3       | Braille        |
| 15      | System         |

On the keyboard channel, notes are HID Usage IDs up to `0x7F`, and CCs carry the
rest:

| CC   | Meaning                                                  |
|-----:|----------------------------------------------------------|
| 0x01 | Modifier bitmask                                         |
| 0x02 | Eject key: `127` presses it and `0` releases it          |
| 0x03 | Presses the HID Usage ID `0x80` + value                  |
| 0x04 | Releases the HID Usage ID `0x80` + value                 |

The keys かな (`0x90`) and 英数 (`0x91`) of a Japanese keyboard are in the upper
range.

iOS hides the software keyboard while a hardware keyboard is connected.
When no confirmation is pending, press BOOTSEL to send Eject and toggle the
software keyboard. Holding the button toggles it only once. Any later key
press on the HID keyboard hides it again, so press BOOTSEL after typing.
iOS ignores Eject while no text field is focused.

The system channel has these CCs:

| CC   | Meaning                                                  |
|-----:|----------------------------------------------------------|
| 0x00 | LED: `0` is off, `127` is on, anything else blinks       |
| 0x01 | Confirmation: `1` to `127` starts one with this number, and `0` cancels it |

Each mouse channel is self-contained: clicks arrive as Note On/Off and
movement as CC, so the relative (ch 1) and absolute (ch 2) interfaces each
report their own buttons and position with no cross-routing. The host sends
clicks on the absolute mouse channel so the press is reported by the same
interface that owns the visible cursor.


Confirmation
------------

The host can ask the user to allow or deny something with the BOOTSEL button.
Unlike anything on the screen, the host can't press it by itself.

- Hold the button for a second to allow.
- Press it shortly to deny.

A button that is already held when the confirmation starts has to be released
first. The board answers once, with this SysEx message:

```
F0 7D 02 <number> <0: allow, 1: deny> F7
```

| State                | RP2040-One       | Pico           |
|----------------------|------------------|----------------|
| Waiting              | Orange, blinking | Fast blinking  |
| Button is held       | Orange           | On             |
| Allowed              | Green for 1 s    | On for 1 s     |
| Denied               | Red for 1 s      | Off for 1 s    |

Use `mobile-automation confirm` to try it. RESET can't answer, because it restarts
the board. Holding BOOTSEL while plugging in the board still starts the
bootloader.
