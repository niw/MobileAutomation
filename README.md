Mobile Automation
=================

An experimental project to run agent automation on iOS devices.


Overview
--------

A set of applications, libraries, and firmware to control iOS devices.

It uses a composite USB MIDI and HID device implemented in the Raspberry Pi
Pico (RP2040) firmware. The application communicates with the firmware via
MIDI messages to read screen items and control the iOS device.

By using standard MIDI and HID protocols, the application can control iOS
devices without any additional permissions.


Structure
---------

- `Firmware`

  A firmware for Raspberry Pi Pico (RP2040) that implements USB MIDI
  and HID composite device. See `Firmware/README.md` for details.

- `Applications/MobileAutomationClient`

  An iOS app to manually drive a connected device: a command palette,
  D-pad, key buttons, and a live log.

- `Applications/MobileAutomationAgent`

  An iOS app to chat with an agent that drives a connected device,
  using ScreenCaptureKit for vision and an LLM (Anthropic, OpenAI,
  or the on-device Foundation Model) to decide actions.


Build
-----

### Firmware

The firmware targets RP2040 boards and is built with the Pico SDK and CMake.
Set the environment variables for the SDK and ARM toolchain, then build:

```bash
export PICO_SDK_PATH="/path/to/raspberrypi/pico-sdk"
export PATH="/path/to/arm-gnu-toolchain/bin:$PATH"

cd Firmware
make build

# Put the board in BOOTSEL mode, then flash firmware.uf2 to it.
make write
```

The default board is the Raspberry Pi Pico. For the Waveshare RP2040-One,
pass `BOARD=waveshare_rp2040_one`. See `Firmware/README.md` for board
selection and the per-role build flags.

### Client CLI

The `mobile-automation` CLI is a Swift Package executable. Build and run it
with the Swift toolchain (Swift 6.3 / macOS 26 or later):

```bash
cd Packages/MobileAutomationSupport

# Build only.
swift build

# Build and run (passes arguments to the CLI).
swift run mobile-automation --help
```

### MobileAutomationClient and MobileAutomationAgent

Both iOS apps use [XcodeGen](https://github.com/yonaskolb/XcodeGen) to generate
their Xcode projects from `project.yml`. Generate the projects first (from
the repository root):

```bash
make xcodegen
```

By default both apps build with `CODE_SIGN_STYLE = Automatic`. To override
code signing locally (for example, to use manual signing), create
`CodeSigning-Local.xcconfig` in the app's `Configurations` directory.

```
CODE_SIGN_STYLE = Manual
DEVELOPMENT_TEAM = ...
PROVISIONING_PROFILE_SPECIFIER = ...
```

Then open and build either app in Xcode. MobileAutomationClient targets
iOS 26. MobileAutomationAgent targets iOS 27 and needs Xcode 27 or later. Its
screen capture works only on a real device:

```bash
open Applications/MobileAutomationClient/MobileAutomationClient.xcodeproj
open Applications/MobileAutomationAgent/MobileAutomationAgent.xcodeproj
```

Or build from the command line, for example:

```bash
xcodebuild \
    -project Applications/MobileAutomationClient/MobileAutomationClient.xcodeproj \
    -scheme MobileAutomationClient \
    -destination 'generic/platform=iOS' \
    build
```


Usage
-----

Connect the Pico controller to the iOS device you want to control over USB. The board
presents itself as a composite USB MIDI + HID device: the host sends
commands as MIDI messages, and the board injects them back as HID keyboard,
mouse, and Braille events. Reading the screen relies on VoiceOver streaming
Braille display updates back over MIDI.

### Accessibility setup

Some HID roles require an iOS accessibility feature to be enabled on the
device you are controlling:

- **VoiceOver** — required for Braille keyboard usage. Enable it under
  **Settings → Accessibility → VoiceOver**. iOS recognizes the Pico controller as a
  Braille display (VoiceOver → Braille), which both accepts Braille input
  and streams the screen-state updates the client reads back.

- **AssistiveTouch** — required for mouse usage on iPhone. Enable it under
  **Settings → Accessibility → Touch → AssistiveTouch** so the HID mouse
  drives an on-screen pointer. Also turn on **Show Onscreen Keyboard** there to
  use the onscreen keyboard while the Pico controller is connected.

Enable VoiceOver and/or AssistiveTouch depending on which roles you intend
to use.

### Software keyboard

With a text field focused, press the Pico controller's BOOTSEL button to show
or hide the iOS software keyboard. While a confirmation is pending, the
button only answers the question.

### Client CLI

Run the CLI with a subcommand. On launch it locates the first CoreMIDI
destination whose name contains `pico` and prints it to standard error.

```bash
cd Packages/MobileAutomationSupport

# Type letters, digits, spaces, tabs, newlines and , . - /
swift run mobile-automation type "hello world"

# Press a HID Usage ID (0x28 = Enter).
swift run mobile-automation key 28

# Show or hide the iOS software keyboard. Works only while a text field is focused.
swift run mobile-automation eject

# Move and click the absolute mouse.
swift run mobile-automation absolute-mouse 16384 16384
swift run mobile-automation absolute-click left

# Wait for the BOOTSEL button. Hold it to allow, or press it shortly to deny.
swift run mobile-automation confirm

# Stream Braille screen-state updates (Ctrl-C to stop).
swift run mobile-automation braille

# List all subcommands.
swift run mobile-automation --help
```

Available subcommands include `type`, `key`, `press`, `release`, `modifier`,
`eject`, `mouse`, `scroll`, `click`, `absolute-mouse`, `absolute-scroll`,
`absolute-click`, `led`, `confirm`, `braille`, `braille-chord`, and `braille-routing`.

### MobileAutomationClient

Run the Client app on the iOS device that is connected to the Pico controller. It
discovers the board over CoreMIDI and gives you manual control:

1. Plug in the Pico controller. The app connects by itself, unless you have tapped
   **Disconnect**.
2. Drive the device with the D-pad, key buttons, and command editors
   (type text, tap keys, toggle the software keyboard, move/scroll the
   mouse, send Braille chords and routing keys, set the LED).
3. Watch the live log to confirm each action.

### MobileAutomationAgent

The Agent app is a chat with an agent that drives the device. Run it on the device
that is connected to the Pico controller.

At launch, a **Set Up** card in the chat shows what is missing. To see all of it again,
use **Show Setup in Chat** in **Settings**:

1. **API Key** — opens **Settings**. Provide a key for your chosen model provider
   (Anthropic or OpenAI), or select the on-device Foundation Model. The Foundation
   Model does not receive screenshots.
2. **Controller** — connects by itself when the Pico controller is plugged in,
   unless you have tapped **Disconnect**.
3. **Screen Capture** — tap **Start** and allow sharing the entire screen so the
   agent can see it. iOS asks for this every time.
4. **AssistiveTouch** — turn on **AssistiveTouch** and **Show Onscreen Keyboard**
   under **Settings → Accessibility → Touch → AssistiveTouch**, so that the agent
   can use an on-screen pointer and the onscreen keyboard. **Open Settings** opens
   these settings. Then tap **Test** to check that the pointer works. It clicks the
   button once with the controller.

Then write what you want, such as "Open Settings and toggle Wi-Fi.":

- The agent knows the conversation, so the next message can be "Turn it on again".
- A pill shows what the agent does. Tap it for the transcript with the screenshots.
- You can send more messages while the agent works. It takes them into account after
  the current action, and goes on. The stop button ends the work.
- If something is missing during the work, the agent shows a card for it, and goes on
  when it is ready.

The agent types English and Japanese. If iOS has a Japanese keyboard, add an English
one too. The agent selects the right one by itself, which needs the current firmware.

With Anthropic or OpenAI, screenshots of the entire screen are sent to the
provider during the work. To start faster, the app also sends the system prompt
and tool definitions while you write, which costs a small amount.

### Chat history

There is one chat, which never ends. The agent gets the recent messages, a summary
of the older ones, and can search the whole chat. Writing the summary needs an
additional request to the provider from time to time.

The chat is saved on the device without the screenshots. It is not in backups, so it
does not move to a new iPhone. Touch and hold a message to delete it together with
the rest of its turn, or use **Delete Chat History** in **Settings**. The agent then
forgets it as well.

### Questions

The agent asks before it sends, buys, deletes or publishes something that you
have not told it exactly, when a message is unclear, and when it reaches **Max
Steps**. It then stops, and your answer starts it again. You can answer:

- On the card in the chat, or with a message.
- In the notification. Touch and hold it to see the buttons.
- In the Live Activity. In the Dynamic Island, touch and hold it.
- By voice during a call.
- With the BOOTSEL button of the Pico controller, if there are two choices. The LED
  blinks while it waits. Hold the button for a second for the first choice, or press
  it shortly for the second one. This also works while the iPhone is locked, and
  needs the current firmware.

This depends on the model, so it is no guarantee. Watch the agent when a mistake
would be expensive.

### Floating transcript

Turn on **Floating Transcript** in **Settings** to see what the agent does while
other apps are open. A floating window appears when you leave the app during
the work or a voice call. It closes when you return, or 10 seconds after the work ends.
If you close it yourself, it only comes back after you return to the app.

Choose what it shows with **Show**:

- **Current Step** — what the agent does right now, in large text.
- **Last Steps** — the last few steps in smaller text.

Good to know:

- The window is black in the screenshots of the agent, and it can't click what is below.
  Move the window if it is in the way, or swipe it to the edge of the screen to hide it.
- It does not show what the agent types.

### Voice call

You can talk with the agent while it works, also while other apps are open.
[GPT-Live](https://developers.openai.com/api/docs/guides/live) listens and
speaks. The model provider selected in **Settings** still controls the device.

1. In **Settings**, select OpenAI as the provider and store an API key. Voice
   calls need it with any provider, so you can select another one afterwards.
   Then turn on **Voice Call**.
2. Tap the phone button, and say what you want.

A new spoken request, a correction or "stop" interrupts the current work. Hanging up
does not. The call ends by itself after 3 minutes without speech or work.

During a call, the microphone audio is sent to OpenAI. A call costs $0.05 per
minute, also while nobody speaks, and the model that controls the device is
billed separately.

What you and the agent say appears in the chat, and you can also type during a call.
A Live Activity shows the duration, the request and what the agent does, and has a
button to hang up.

### Speed

These options in **Settings** trade speed against accuracy and cost:

- **Reasoning Effort** — `Low` is the default and the fastest. Raise it if the
  agent makes mistakes. Choose `Model Default` for a model that does not
  support this setting.
- **Fast Mode** — faster responses at a higher price. Off by default. It is
  shown for OpenAI, and for the Anthropic models that support it.


Acknowledgements
----------------

The agent loop is inspired by [opendive](https://github.com/elreco/opendive).


License
-------

This project itself is provided under the [MIT license](LICENSE).
