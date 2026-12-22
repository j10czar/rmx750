# RMX-750

RMX-750 is a standalone Mac drum and noise instrument. Play a one-shot, hold a beat division to roll the selected drum, then release the effects with Kill. The output is a separate stereo layer. The app never processes the DJ mix.

## Build and run

Use macOS 14 or newer and a recent Apple Swift toolchain with Swift Testing and the macOS SDK. There are no external packages. The currently tested environment is Apple silicon with macOS 27 and Swift 6.4.

```sh
scripts/test.sh
scripts/package.sh
```

Double-click **dist/RMX750.app** in Finder. You can copy it to Applications. The local build is ad hoc signed and has no Developer ID signature or notarization. No helper process or browser is needed. Launch starts with silent audio, Snare, 132 BPM, Tap mode and live controls reset. Drag the title bar to move the window. The pin keeps it above other windows. The violet strip shows the current beat or roll interval and the last control adjustment. The arrows change its size.

## Play

Keep the window focused for keyboard input. **Keys** opens the current key guide. **Control** opens an interactive LPD8 MK2 diagram. **Map** edits the bindings.

| Keys | Action |
| --- | --- |
| Q W E R | Kick, snare, clap, hi-hat |
| A S D F | Roll at 1/8, 1/4, 1/2 or 1 beat |
| H | Latch the current roll, arm the next one, or release Hold |
| Escape | Release Hold and fade the two noise sources |
| T / M | Tap tempo / cycle Tap, Auto and Link |
| 1 2 3 4 | Raise Noise Vol, Mod, White and Spiral Up |
| 5 6 7 8 | Raise Drum Vol, Pitch, Swing and Reverb |
| Shift + number | Lower a knob |
| Z / X | Zero White / Spiral Up |

Hold two number keys to move two knobs together. Each knob keeps the direction it had on key-down. For example, hold 3, then hold Shift and 4 to raise White while lowering Spiral Up. Release either key independently. Click a knob and use the arrows, drag vertically, or double-click to zero it. Pitch spans zero to twelve semitones. Click the BPM digits for direct entry from 50 to 240.

Kill preserves held roll pads and drum volume. Each active noise control must reach zero before it can sound again. The amber prompt identifies which one. The short release room is independent of drum reverb. Mod at zero bypasses periodic gain and filter movement. Spiral still uses two moving delay taps for rising echoes. For immediate silence choose **Settings → Emergency mute**. Start audio there to resume.

## Routing and sounds

Use the gear menu's **Audio output** submenu to follow the Mac default or choose a specific device. The menu shows the current route. A selected device that disappears goes offline. Reconnecting, changing devices or changing sample rate resets active effects and rolls. Start with the mixer fader down and trim low. Connect the headphone jack to a stereo LINE input with a 3.5 mm to dual RCA cable and cue before bringing up the fader. The 4 badge is a routing reminder. Choose a separate system alert output in macOS.

The built-in kit is synthesized at startup. **Settings → Drum kit** lets you replace individual sounds with local mono or stereo files of up to ten seconds. Imported sounds are converted to 44.1 kHz mono WAV in the app's Application Support folder. Back up a local sound before replacing it. Missing slots use the synthesized defaults. No samples are bundled.

## MIDI

Choose **Control → MIDI Input**, then **Edit MIDI**. Click a row and move a knob or press a pad. Right-click a MIDI row to assign a number or clear it. Duplicate assignments swap. Bindings persist locally. The selected source accepts notes and CC messages on all channels. The diagram assumes you learn the controls in the illustrated positions. There is no factory mapping or device LED output.

Map all eight knobs. Nudge each one and return it to zero, leaving all eight at zero simultaneously. This arms MIDI and sets the live knobs to zero, so raise Drum Vol before playing. Repeat after reconnecting. Keyboard and pointer controls work while MIDI is waiting. Program, Note, Prog Chng and CC on the controller are mode selectors. The separate utility buttons remain available in the app.

## Tempo

- **Tap** averages up to five taps. A gap over 1.6 seconds starts a new sequence.
- **Auto** requires choosing a source from the tempo menu. System capture uses ScreenCaptureKit with the app's audio excluded. Allow screen and system audio capture when requested. External inputs use microphone permission. The app analyzes transients locally at 75–180 BPM. No audio or video is saved. Music playing from USB on a standalone player needs a routed input or Link.
- **Link** listens passively for compatible beat packets on UDP 50001 and player status on UDP 50002. Grant local network access if prompted. If another app owns the ports, free them when safe and choose Retry Link. The app sends no discovery packets, player commands or master requests. Status can be unicast and unavailable. A single player without status is marked ONLY. Multiple players without an unambiguous master require a deck choice. Manual selection persists until Follow master is chosen. Loss of fresh beats holds the tempo and reports lost sync.

The player protocol is experimental. See the [beat packet analysis](https://djl-analysis.deepsymmetry.org/djl-analysis/beats.html) and [player status analysis](https://djl-analysis.deepsymmetry.org/djl-analysis/vcdj.html). The [LPD8 MK2 guide](https://cdn.inmusicbrands.com/akai/LPD8/LPD8%20mk2%20-%20User%20Guide%20-%20v1.2.pdf#page=4) describes the physical controls. This is an independent project.

## Verification

Run `RMX_SOAK=1 scripts/test.sh` for a 30-minute offline render with changing tempo. The click test measures generated sample positions against synthetic beat timestamps. It excludes network jitter and analog latency. To check the interface on a Mac with an output device, run `swift run RMX750 --check-ui` in a debug build. This opens the window briefly, exercises two keys and writes app-only previews to the temporary directory.

Hardware validation is pending. Before a live set, check the following with the output cued.

1. Connect the XDJ-AZ by Ethernet and play a USB track. Check deck, BPM, pitch changes and the beat indicator, then switch master with two tracks playing. Try manual deck selection. Unplug Ethernet for three seconds and reconnect. Check for loss, recovery and duplicate hits.
2. Learn the LPD8 MK2's actual messages, verify zero arming and test overlapping rolls, releases, Kill, reconnect and any utility messages.
3. Check Auto against a known source. Verify denial and recovery, headphone removal, sleep and wake, and moving between displays. Compare a recorded 120 BPM click to the analog roll return before relying on phase alignment.
