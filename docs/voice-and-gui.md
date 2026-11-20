# Voice and the framebuffer shell

Phase 6 adds speech and a small display shell. Both stay on the device. They call `aios ask` and `aios do`. They do not call a hosted model.

## Voice

`ai-os-init` starts `aios-voiced`. It listens on `/run/aios/voice.sock`.

```text
aios voice status
aios talk
aios talk /usr/share/aios/smoke.wav
aios wake /usr/share/aios/smoke.wav
```

`aios talk` with no file records four seconds with `arecord` when that tool exists. That is the push-to-talk path. A wav argument skips the microphone, which is how QEMU and the host test run.

`aios wake` does the same after the wake word. The default word is `aios` (`AIOS_WAKE_WORD`). A transcript that does not start with that word is ignored.

Speech to text is whisper.cpp `whisper-cli` and the ggml file from `scripts/fetch-voice.sh` (`ggml-tiny.en.bin` on the model disk). A question (`what`, `who`, `why`, `when`, `where`, `how`, or a `?`) goes to `aios ask`. Anything else goes to `aios do`. The text is an argument. It is not passed to a shell.

Speech out prefers `piper` when `AIOS_PIPER_BIN` and `AIOS_PIPER_MODEL` are set. The image builds `espeak` with no audio backend, so it writes a wav. If neither program is present, the service writes a short tone so the path still finishes. `AIOS_TTS_BIN` replaces that choice for tests.

A pending audit record is spoken as `Approval needed. Say approve N or deny N.` The service does not approve it. Saying the words does not approve either: the person still runs `aios approve` or `aios deny`. The chat lines are appended to `/var/lib/aios/chat.log`.

## Framebuffer shell

`aios-gui` draws one 640x480 frame:

- chat, from the chat log
- approval, from audit records that are still `pending`
- audit, the last lines of the log
- launcher buttons: Ask, Do, Talk, Audit

The brand line is `Built by Axe's Era Enterprises`.

```text
aios gui --once /tmp/aios-gui.ppm
aios gui --fb /dev/fb0
```

`--once` writes a PPM. `--fb` also writes 32-bit pixels to a framebuffer device. Init does that only when `/dev/fb0` exists. QEMU `virt` has no framebuffer, so the smoke test checks the PPM and the panel list on the serial console.

## Build

```text
scripts/fetch-model.sh
scripts/fetch-voice.sh
scripts/build.sh
scripts/run-qemu.sh --smoke
```

`scripts/voice-gui-selftest.sh` checks the service with stand-in speech programs. It does not download whisper.cpp or the weights. CI runs that script. The weights stay out of git.
