# Hush checks

Run from the repository root. The physical camera and microphone stay off in these tests.

## Offline tests

```sh
./tests/offline.sh
```

The test uses a simulated transport and distinct frame and audio bytes for each take. It checks that the media belong to the current take, from 0.6 to 10 seconds, that audio and silent requests stay separate, and that a tier downgrade invalidates the cached request.

## Live tests

These checks make **billed API calls** with the public [SPECTRE speech sample](https://github.com/filby89/spectre/tree/0b339a8486ab0869466d145628be03c56eb6c2b9/samples/LRS3). Use the key setup in the main README. To prepare test files with [uv](https://docs.astral.sh/uv/), run the following once. Python is only needed for preparing fixtures.

```sh
uv run --no-project --python 3.11 --with av==18.1.1 tests/prepare_sample.py
uv run --no-project --python 3.11 --with av==18.1.1 --with numpy tests/quiet_fixture.py
./build-mac.sh
Hush.app/Contents/MacOS/Hush --self-test "$PWD/.test-media"
```

The scripts verify source hashes and prepare a video-only clip, a still face, and a matching speech track attenuated to −60 dBFS. Hush runs its normal crop, motion check, resampling, gain and API logic. A still face should be rejected locally. The two moving tests use silent video and quiet speech respectively. The test also checks that scoring uses the original prediction after editing.

Append `--benchmark` to the last command for three additional quiet speech takes. The log reports elapsed milliseconds after release, submitted frame count, audio duration, and HTTP request count in the rounds field. The first successful full read can supply a reusable pre-media request. A later take still has to submit its own recording.

## Example run

On one 16 GB M5, the previous version took 3.26 and 3.10 seconds with quiet speech. The updated version took 3.80 seconds for its first quiet take and 2.74, 1.83 and 2.46 seconds on repeats. Each repeat used one request, 35 frames and 1.4 seconds of audio. All quiet takes matched the reference “It’s just not possible.” The silent take returned “It’s just impossible.” Still video produced no text. These are timings for one repeated sample under variable network conditions. They do not establish accuracy on silently mouthed speech.
