# Hush

Mouth a short English sentence, release Space, and edit the result. Hush is a native Mac app for experimenting with quiet dictation. It uses GPT-6.3 Astra Fast to interpret lip movement and faint audio together.

![Hush on macOS with camera and microphone off](docs/hush.png)

## Run on Apple Silicon

You need macOS 14 or later, the Xcode command line tools, an internet connection and a billed OpenAI API key with access to [Astra Fast](https://developers.openai.com/api/docs/guides/fast-mode).

```sh
git clone https://github.com/diegocp01/lip-reader.git
cd lip-reader
touch .env.local && chmod 600 .env.local
open -e .env.local
```

In the editor, save a single line containing `OPENAI_API_KEY=` followed by your own key. Keep this file private. Then run **`./Hush.command`**. On the first launch it builds and signs the app locally. To rebuild after editing the source, run `./build-mac.sh && open ./Hush.app`. The app reads the key file from the original project directory. Keep the folder in place or rebuild after moving it.

## Dictate

1. Click **Start camera** and grant camera and microphone access. Face the light and keep your lips in view.
2. Hold **Space** or the purple button. Wait for **Capturing**, mouth a sentence and release. Leave a beat at each end. Hush automatically releases at ten seconds. Press Esc during capture to discard.
3. Edit, **Copy**, **Clear**, or hold again to append. Esc leaves the editor. **Try again** adds nothing.

**Test mode** offers ten phrases followed by “pat” and “bat.” Enter your intended words after each prediction. Hush compares them with the original prediction and shows word error rate and release-to-text latency. The test phrase, answers and edits stay out of the request.

## Privacy and cost

The preview stays local. Apple Vision tracks one face and checks for lip movement during a hold. The inset shows the mouth crop. The microphone runs only while holding. Hush boosts quiet audio by up to 30 dB, so **nearby conversations may be audible**. Changing apps stops capture. The preview turns off after a minute of inactivity.

On release, valid takes go to OpenAI’s [native video reader](https://developers.openai.com/api/docs/guides/tools-video-understanding) as timestamped mouth frames and synchronized audio. API charges apply. Hush checks the Fast tier and media coverage before showing a result. It uses no second model and never types into other apps. Esc during reading cannot retract data already sent.

Hush keeps clips in memory, uses an ephemeral connection and sets `store: false`. It creates no OpenAI Files objects. [OpenAI data policies](https://developers.openai.com/api/docs/guides/your-data) still apply. To reduce latency, Hush can reuse Astra’s initial request for frames and audio for 15 minutes. That request precedes all recording data. Each prediction uses only the current take.

## Testing

Run `./tests/offline.sh` to check request isolation and variable clip lengths without credentials. [Live benchmark instructions and results](tests/README.md) cover a frozen face, silent video and very quiet speech. These checks use prerecorded speech. Real silent accuracy depends on the speaker and framing. Similar-looking words may be indistinguishable.
