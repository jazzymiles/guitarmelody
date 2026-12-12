<img align="right" src="macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_128.png" width="96" height="96" alt="GuitarMelody app icon">

# GuitarMelody

**English** · [Russian](README.ru.md) · [Releases](https://github.com/jazzymiles/guitarmelody/releases) · [Build status](https://github.com/jazzymiles/guitarmelody/actions/workflows/verify.yml)

Practice guitar from tablature on your Mac. GuitarMelody listens through a microphone or audio interface, shows where to put your fingers, and follows your playing note by note. Audio processing and file imports run offline.

**[Download GuitarMelody 0.4.0 for Apple Silicon](https://github.com/jazzymiles/guitarmelody/releases/download/v0.4.0-build.7/GuitarMelody-0.4.0-build.7-macOS-arm64.zip)** · macOS 12 or later · [SHA-256](https://github.com/jazzymiles/guitarmelody/releases/download/v0.4.0-build.7/GuitarMelody-0.4.0-build.7-macOS-arm64.zip.sha256) · [Release notes](https://github.com/jazzymiles/guitarmelody/releases/tag/v0.4.0-build.7)

Open the ZIP in Finder and drag `GuitarMelody.app` into **Applications**. The app is signed with Developer ID and notarized by Apple.

**English and Russian are included.** GuitarMelody follows your macOS language preferences and defaults to English if neither language is listed. To switch, press **⌘,** and choose **Appearance → Language**. If the interface opens in Russian, select the third item in the sidebar and choose **English** from the first menu. Your choice takes effect immediately and is saved for the next launch. Chord symbols such as **Am**, **F♯m7** and **Cmaj7** stay the same in both languages.

## Start practicing

Open a built-in exercise or press **⌘O** to load a tab. Choose a mode and press **⌘Enter** to start or pause.

| Mode | Shortcut | What happens |
| --- | --- | --- |
| Wait | ⌘1 | The cursor waits until you play the expected note or chord. |
| Rhythm | ⌘2 | The cursor follows the beat at your chosen BPM while the app checks your playing. |
| Listen | ⌘3 | Hear the part with your selected guitar sound. No input device is needed. |

Loop a difficult passage with **A–B**, turn on the metronome and count-in, then use **Speed trainer** to raise the tempo after clean passes. The strip above the tab shows the current string and fret even when you hide fretboard hints. **Fret 0** means an open string.

### Strum direction

For chords marked **↓** or **↑** in the tab, play from the bass strings toward the treble strings for a downstroke and in the opposite direction for an upstroke. If GuitarMelody detects the opposite direction, **Wait** asks you to retry and **Rhythm** counts one mistake and keeps going.

**Direction** in the status bar shows how many of the strokes the app could judge were correct. If the strings sound too close together to tell, **Unclear** goes up and you still get credit for a correctly played chord.

An asterisk `*` marks a suggested stroke. In sixteenth-note patterns, suggestions follow the motion of your hand through skipped strokes. Suggestions, single notes, arpeggios and chords checked one note at a time are excluded from direction scoring.

### Connect your guitar

1. Use a microphone for an acoustic guitar. For an electric guitar, use an **Instrument / Hi-Z** input for passive pickups or a **Line In** input for a preamp or processor.
2. Open **Settings → Guitar input**. Choose the device and channel, click **Enable input**, and grant macOS microphone access. External audio interfaces also need this permission.
3. Check the level meter and chromatic tuner. Adjust the noise gate until the input goes quiet between notes. Start with a clean sound and headphones. GuitarMelody leaves live monitoring to your audio interface. Enable direct monitoring there to hear your guitar.
4. Pick again to play the same note twice. If a previous string masks the next note, mute it. For chords, strum or turn on **Check chords one note at a time** in **Settings → Guitar input** to practice each string separately.

## Recognition results

### Strum direction on synthesized guitar in 0.4.0

The [strum test](tool/qa/strum_probe_test.dart) played 89 bars from one GP4 file in **Rhythm** mode at 88 BPM. The built-in electric guitar model generated the audio at 44.1 kHz.

GuitarMelody determined the direction of **863 of 999 strokes (86.4%)**. Of those 863 judgments, **849 were correct (98.4%)** and 14 were wrong. It credited another 131 chords without judging direction and missed 5 chords. When every stroke was played in reverse, the app caught **840 of 999** errors. Direction accuracy on live microphone input has yet to be measured.

### Pitch and note onsets on microphone recordings in 0.3.0

We used 40 microphone recordings from [GuitarSet](https://zenodo.org/records/3371780). We tuned the detector on 20 recordings and evaluated it on the **other 20 recordings**. The test set contains 11 solos, 9 accompaniments and 2,672 annotated note onsets. Some guitarists appear in both groups. The baseline is the development snapshot taken before the recognition refactor.

| Metric on held-out recordings | Baseline | 0.3.0 |
| --- | ---: | ---: |
| Correct primary pitch in frames with one annotated pitch | 80.7% | **81.8%** |
| Frame-level pitch F1 | 55.9% | **61.2%** |
| Note onset F1 with matching pitch | 25.0% | **34.5%** |
| Exact match of all pitches in multi-note frames | 3.9% | **7.4%** |
| Share of frames with no annotated notes where the detector reported a pitch ↓ | 53.5% | **48.4%** |

F1 balances precision and recall. Version 0.3.0 reported 6,487 onsets, of which 1,582 matched the annotations (24.4% precision). This covers 59.2% of the annotated onsets (recall). A pitch match requires the correct octave. An onset match also requires the right timing, within ±50 ms after a fixed 48 ms offset. These scores describe the detector before the app compares your playing with the tab.

**What this means for chords.** Recognizing every sounding string remains difficult. Strum mode checks both pitches in a two-note chord. Two shared tones can be enough to accept a larger chord, so similar chords can be confused. Use the note-by-note setting to check a voicing more closely.

**Synthetic tests.** Across five sample rates from 16 to 96 kHz, the [end-to-end test](test/live_pitch_test.dart) credited **120 of 120 notes** in their 150 ms windows. It registered **0 false repeats** in 60 changes to a different note and 45 sustained notes. These controlled signals test the cursor and scoring logic separately from the microphone benchmark.

[Benchmark script](tool/qa/benchmark_pitch.py) · [Full results and methodology in Russian](docs/recognition-audit.md)

## Import tabs and scores

Press **⌘O**, drag a file into the window, or use **Open With** in Finder. Try the [open strings exercise](assets/demo_tabs/open_strings.txt) or the [Guitar Pro example](assets/demo_tabs/example.gp).

| Format | Import behavior |
| --- | --- |
| Guitar Pro 3–8 · `.gp3` `.gp4` `.gp5` `.gpx` `.gp` | Switch between supported six-string tracks. Windows-1251 Cyrillic metadata is supported. Playback uses the initial tempo and follows written bar order through repeats. |
| MusicXML · `.musicxml` `.xml` `.mxl` | Open partwise scores and compressed MXL files, select a part, and use written string and fret positions or automatic fingering. |
| Standard MIDI · `.mid` `.midi` | Choose a guitar track from a multitrack file and map its pitches to six strings. |
| ABC · `.abc` | Import notes, chords, meter and tempo with automatic fingering. Playback keeps the initial meter and tempo throughout the piece. |
| Text tabs · `.txt` `.tab` | Use six lines in `e B G D A E` order, high to low. Multi-digit frets, vertically aligned chords and `Title:`, `Artist:`, `BPM:` headers are supported. |

Files can be up to **8 MB** with **20,000 events per part**. ZIP archives can contain up to 256 entries, with 16 MB per entry and 32 MB total after decompression.

Search the local library by title, artist or filename. The `⋯` menu lets you rename or hide an entry and undo hiding. These actions leave the original file untouched.

## Playback and display

Open **Chord catalog** and click a diagram to hear the chord. Use the arrows to try different fingerings. To compare guitar sounds, open **Settings → Playback**, choose a sound and click **Preview sound**.

- **Acoustic guitar** uses steel strings by default. Choose **Classical guitar (nylon)** for a softer tone.
- **Clean electric guitar** and **Overdriven electric guitar** use compatible GarageBand or Logic instruments when available, with a six-string physical model as the fallback.
- **Custom SoundFont** loads a local `.sf2` or `.dls` bank. **Reference tone** models the plucked strings without samples or amplification.

Under **Settings → Appearance**, choose a light, dark or system theme and one of four color schemes.

## Recognition limits

- For individual notes, the app checks pitch. Playing the same pitch on a different string or fret also counts.
- The [native pitch tests](test/native/check_pitch.py) cover 102 synthetic tone cases spanning MIDI 24–108. Polyphonic detection covers MIDI 35–96.
- Automatic fingering assumes a six-string guitar in standard tuning or the tuning supplied by the score.
- Bends, slides, harmonics and palm muting are not scored as separate techniques.

## Build and test

Install Flutter, Xcode, CocoaPods and Python 3 on macOS. Release 0.4.0 and GitHub Actions use Flutter 3.38.5 with Dart 3.10.4.

```sh
flutter pub get
flutter run -d macos
```

Run `./scripts/verify.sh` for static analysis, Flutter tests, native pitch, playback and importer checks, and a release build. All **138 Flutter tests** passed locally for 0.4.0. [View GitHub Actions runs](https://github.com/jazzymiles/guitarmelody/actions/workflows/verify.yml)

<details>
<summary>Run individual checks and reproduce the benchmark</summary>

```sh
flutter analyze
flutter test
python3 test/native/check_pitch.py
python3 test/native/check_playback.py
python3 tool/importer/check_native.py
flutter run -d macos -t tool/qa/native_smoke.dart
```

To check strum direction, use your own Guitar Pro file. Its first track must contain only chords with explicit stroke markings and include both directions (↓ and ↑). By default the test plays the first eight bars. Change `STRUM_BARS` to select a longer or shorter passage under five minutes.

```sh
STRUM_TAB="/path/to/rhythm.gp4" STRUM_BARS=8 REQUIRE_DIRECTION=1 flutter test --no-pub --timeout 5m -r expanded tool/qa/strum_probe_test.dart
```

The test compares the same audio against the original and inverted arrows. With `REQUIRE_DIRECTION=1`, matching strokes must score higher than reversed strokes.

The optional benchmark reads the original `audio_mono-mic.zip` and `annotation.zip` from [GuitarSet](https://zenodo.org/records/3371780). Put both archives in `build/recognition/` and run the following command for the 20 held-out recordings.

```sh
python3 tool/qa/benchmark_pitch.py build/recognition --offset 20 --count 20
```

</details>

<details>
<summary>Configure local signing and build a notarized ZIP</summary>

Open `macos/Runner.xcworkspace` in Xcode and choose the `Runner` scheme. For local signing, create `macos/Runner/Configs/LocalSigning.xcconfig`. Git ignores this file.

```xcconfig
DEVELOPMENT_TEAM = YOUR_TEAM_ID
PRODUCT_BUNDLE_IDENTIFIER = com.yourdomain.guitarmelody
LOCAL_CODE_SIGN_IDENTITY = Apple Development
```

With Developer ID signing and Apple account access configured, run `./scripts/build_notarized_macos.sh`. It submits the app to Apple, attaches the notarization ticket and verifies the result. The app and `GuitarMelody-<version>-build.<n>-macOS-<arch>.zip` are written to `build/distribution/`.

</details>

## Dependencies and credits

- Guitar Pro import uses [alphaTab 1.8.4](https://github.com/CoderLine/alphaTab/tree/v1.8.4) under [MPL 2.0](assets/importer/LICENSE.alphaTab). The [bundled library](assets/importer/alphaTab.min.js) is unmodified. GuitarMelody provides a [JavaScript adapter](assets/importer/normalize.js).
- The bundled SoundFonts include FluidR3 GM by Frank Wen, distributed by Benjamin Gleitzman under MIT, and FreePats Spanish Classical Guitar under CC0 1.0. See the [licenses and attribution](assets/soundfonts/LICENSE_SOUNDFONTS.txt).
- The starter exercises, demo tabs and [Guitar Pro test fixture](test/fixtures/exercise.gp) were created for GuitarMelody.
