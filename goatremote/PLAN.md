# CouchRemote — personal GoatRemote clone

Outcome: a menu-bar macOS app on this machine that makes a paired Apple Siri Remote + voice + local AI feel like a TV remote for the Mac.

Not for sale. Independent implementation. Do not copy GoatRemote binaries, assets, or code.

Last updated: 2026-08-24

## Fact vs assumption

**Fact**
- GoatRemote is a paid macOS app: Siri Remote (or phone) trackpad + voice → command or dictation, local models, Mac-as-TV.
- This Mac: macOS 26.6, arm64, Xcode, Speech.framework, FoundationModels.framework, MultitouchSupport.framework.
- Gen-2/3 Siri Remotes pair over BLE and show up as HID. Buttons and the clickpad can be read with IOHIDManager + MultitouchSupport. Multiple open-source apps already do this.
- The remote microphone is not a normal Bluetooth audio device. macOS does not expose it in CoreAudio. Starting the voice stream is host-activated. Public CoreBluetooth cannot reach the HID GATT service. The only documented macOS workaround is Apple PacketLogger + a decoder (fragile, needs Additional Tools for Xcode).
- GoatRemote also accepts the Mac mic and a phone-browser remote. Those paths do not need the remote's BLE voice protocol.
- No Siri Remote is currently paired on this Mac.

**Confirmed**
- Remote is **A2540** — Siri Remote 2nd gen (2021, Lightning, clickpad). Siri/mic button is the right-side button.
- David wants to speak into **that remote microphone**, not the Mac mic.

**Assumption**
- A2540 HID product ID is one of the known Apple remote PIDs (or the device name contains Siri/Remote). We match both.
- Holding Siri may start a BLE voice stream. On macOS the audio is not a CoreAudio device. v1 captures HID input reports while Siri is held, decodes Opus with libopus when the payload looks like voice, then runs Apple Speech. If HID reports are empty, that is a real blocker to log — Mac mic is a menu fallback only.

## Scope

**In (v1 — usable TV)**
- Pair A2540 over Bluetooth.
- Trackpad moves the pointer. Center press clicks. Circular / edge scroll.
- Volume, play/pause, back, TV/home mapped to useful TV actions.
- Hold the **right-side Siri button**, speak into the remote mic, release → Apple Speech → command or dictation.
- Starter commands: open YouTube / Netflix, new Chrome tab, play/pause, fullscreen, escape, volume, open Terminal, search for X.
- Menu-bar app. Accessibility + Input Monitoring + Microphone permissions.
- Mac mic is a menu fallback only, not the default.

**Out (v1)**
- Selling, website, Stripe, affiliates.
- GoatRemote UI clone, branding, or assets.
- Shipping llama.cpp / 2–4 GB GGUF models.
- Phone web remote.
- Moondream / "click the pink elephant".
- On-screen keyboard.
- Forking GPL SiriRemoteForge or copying VibeController.
- PacketLogger root daemon (only if HID capture is proven empty on this A2540).

**Later**
- Phone browser remote.
- PacketLogger path if HID voice reports never appear.
- Vision click, on-screen keyboard, per-app mappings.

## Approach (locked unless David changes it)

Native Swift menu-bar app in this folder. Name: **CouchRemote**.

| Layer | Implementation |
|---|---|
| Buttons | IOHIDManager, Apple VID 0x004C, seize duplicate HID interfaces, debounce |
| Trackpad | Private MultitouchSupport (same class of API GoatRemote / Remote Buddy use) |
| Pointer / keys | CGEvent, Accessibility permission |
| Voice capture v1 | Hold Siri → HID input-report capture on the A2540 → Opus decode (libopus) → PCM → Speech. Feature-report 0xAF activation attempted. Mac mic is opt-in fallback. |
| Speech | Speech.framework |
| Command vs type | Foundation Models on-device; fallback: small keyword/intent table |
| Actions | open URLs/apps, keystrokes, media keys, AppleScript only when needed |

Do not reverse-engineer GoatRemote. Do not install a root PacketLogger daemon unless HID capture on this A2540 is empty.

## Phases

1. **HID + pointer.** Pair A2540. Cursor, click, scroll, volume, play/pause.
2. **Remote mic voice loop.** Hold right-side Siri → remote audio → transcript → command or type.
3. **TV command pack.** YouTube, Netflix, fullscreen, tabs, volume.
4. **Phone remote** (optional).
5. **PacketLogger mic** only if Phase 2 HID reports are empty.

## Acceptance (v1)

- [ ] Remote pairs and stays connected after sleep/wake of the remote.
- [ ] Finger on clickpad moves the Mac pointer. Center click is left click.
- [ ] Volume up/down and play/pause work in YouTube in a browser.
- [ ] Hold the right-side Siri button, say "open YouTube" into the remote, YouTube opens.
- [ ] Hold Siri, say a sentence that is not a command, text is typed into the focused field.
- [ ] Menu can show whether the last listen used remote HID audio or the Mac-mic fallback.
- [ ] App is a menu-bar item. Quit from the menu.
- [ ] No GoatRemote process, assets, or license key involved.

## Verification

David uses it on the TV Mac with the real remote. I cannot fully verify pointer feel without the remote paired here. Voice loop can be verified on this Mac with the built-in mic.

## Risks

- **R1.** Wrong remote generation (IR or gen-1 glass). Trackpad path would change or fail.
- **R2.** MultitouchSupport is private. A macOS update can break the trackpad.
- **R3.** Ad-hoc code signing makes Accessibility re-prompt on every rebuild unless we make a stable local signing identity.
- **R4.** Mac mic from the couch will be worse than the remote mic. That is accepted for v1.
- **R5.** Foundation Models may refuse or be slow for tool-like commands. Keep a keyword fallback.

## Hardware lock

A2540, gen 2, Lightning, clickpad, right-side Siri/mic. Pairing: hold **TV/Home + Volume Up for 5 seconds**, Connect in System Settings → Bluetooth. If an Apple TV is on, turn it off or the remote will rebond there. No remote is paired on this Mac yet — David has to pair it before pointer/mic can be verified.
