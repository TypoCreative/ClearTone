# macOS performance review — 2026-11-17

## Changes

- Allocate RNNoise state on Start rather than application launch; preserve the
  existing two-second idle cleanup.
- Reuse capture work-buffer capacity for alternating callback sizes instead of
  reallocating whenever the length changes. Process only the valid sample count.
- Give each input tap its own converter and scratch buffer, removing the explicit
  per-callback ConverterInputBuffer object and avoiding cross-session sharing.
- Keep the RNNoise model, 48 kHz rate, 480-sample frames, mastering converter quality,
  suppression controls and voice finishing profiles. No lower-quality preset was
  added. Existing ARM NEON kernels remain enabled through the vendored code.
- Keep buffer pools bounded and reject stale metrics/output completion callbacks.

## Measurements and limits

Local host: Apple M1 Pro, macOS 26.6.2, arm64. Release XCTest run:

| Check | Result |
| --- | --- |
| RNNoise inference, 500 frames / 5 seconds of audio | 0.361 s total, 0.721 ms/frame |
| Inference CPU time relative to audio duration | About 7.21% of one core, wall-time estimate |
| Voice finishing, 500 frames | Test completed in about 0.008 s |
| Swift regression tests | 12 passed, Debug and Release |

These are synthetic component measurements, not full-app CPU, memory, end-to-end
latency, battery or M1 Air thermal measurements. They are not before/after speedup
numbers. The improvements reduce known allocation work without replacing DSP.
No percentage CPU/RAM reduction or perceptual quality parity is claimed.

Reproduce with:

```sh
swift test --package-path apps/macos/native/swift-engine --disable-sandbox -c release
```

## M1 Air validation still needed

Use the arm64 Release app on an actual M1 Air (including 8 GB configurations).
Run a 30-minute call with the virtual microphone, compare CPU and resident memory
in Activity Monitor and the app, then repeat in menu-bar-only mode. Check audio
continuity and quality with all three profiles, 44.1/48 kHz USB input, Bluetooth
input, sleep/wake, unplug/replug and rapid start/cancel/stop. Compare recordings
at identical strength and preset; record dropped frames and thermal behavior.

## Audio alignment and latency

The bundled RNNoise model delays the signal by 960 samples at 48 kHz, or 20 ms.
In the synthetic impulse regression, a pulse at sample 200 peaks at sample 1160
in both the model output and the 50% mix. ClearTone holds two frames of original
audio to match this delay at every strength. Both paths run in parallel, so the
delay counts once. The first two output frames are silent and live readings start
on the third frame. Restarting clears both histories, even during the two-second
allocation reuse window.

Reduction compares the RMS of that aligned original frame with its blend before
voice finishing. The output meter includes voice finishing. A reduction of 0%
also covers silence or a blend that is louder than its source.

The latency estimate adds three components.

- The fixed 20 ms of model delay.
- The elapsed time from the current frame's post-conversion timestamp through
  processing and enqueue. This includes processing queue wait. For a batch of
  frames the timestamps advance by 10 ms each. Future timestamps contribute
  zero elapsed time.
- 10 ms per outstanding virtual output buffer at enqueue, including the newly
  queued buffer. This component is zero when virtual output is off.

For example, 2.5 ms of elapsed time and three queued buffers give 52.5 ms.
This estimate excludes microphone hardware, input buffering before the tap,
sample-rate conversion, driver timing and the receiving app. The impulse test
does not measure end-to-end call latency.
