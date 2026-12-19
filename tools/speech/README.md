# Spoken lines

The voices of guests, staff, the park manager and the head paleontologist are generated **once, on a
developer's machine**, by a text-to-speech model, and shipped as sound files
in `assets/speech/<voice>/<id>.ogg`. The game only plays those files: nothing
is generated while it runs, no model ships with it, and it never needs a
network.

- `lines.json`: the voices, which group of voices speaks which line, and the
  lines (`id`, `group`, `text`; an optional `say` gives a different spelling
  to the model when it mispronounces something).
- `build.py`: speaks, trims, levels and encodes the clips, and writes
  `assets/speech/index.json`, the list the game reads (`src/game/advisers/speech.zig`).
- `manifest.json`: a hash per clip (text, voice, model, processing), so a
  rebuild only makes what changed.
- `cache/`: the model files. Not in git (see `.gitignore`).

## Building

    # once: fetch the model files (about 354 MB) into tools/speech/cache/
    uv run --python 3.12 --with kokoro-onnx==0.6.1 --with numpy --with scipy --with soundfile \
        python tools/speech/build.py --download

    # every clip whose text or voice changed since the last build
    uv run --python 3.12 --with kokoro-onnx==0.6.1 --with numpy --with scipy --with soundfile \
        python tools/speech/build.py

    # one line in every voice, one clip, one whole voice
    ... python tools/speech/build.py greet
    ... python tools/speech/build.py dave/dave_fence
    ... python tools/speech/build.py old_m/

`--force` rebuilds even unchanged clips. A full build also removes unused
clips and their manifest entries. After rebuilding, run `tools/run.sh test`
and play the revised lines in the game (`tools/godot.sh` or `./play`). Check the clip selection, speaker
and subtitle together.

It runs on the CPU: about 550 MB of memory and 2 to 3 seconds a clip on an
i7-10510U (the whole set in about seven minutes). Clips are made one at a
time. The download is anonymous and is the only time the network is used;
the text of the lines never leaves the machine.

Each clip is resampled to 22.05 kHz mono, trimmed to the speech (20 ms
before, 100 ms after), leveled to -20 dBFS RMS with the soft limiter of
`tools/sound/lib.py`, and written as Vorbis. The table printed at the end
gives each clip's length, peak, RMS, speaking rate, longest inner pause,
clipped samples and size, and marks clips whose numbers look wrong (too
fast or slow for the text, a long pause, clipping, wrong level).

## Checking the shipped dialog

    uv run --with numpy --with scipy --with soundfile python tools/speech/build.py --check
    uv run --with numpy --with scipy --with soundfile python tools/speech/build.py --check c_beatrix/st_beatrix_z
    uv run --with numpy --with scipy --with soundfile python tools/speech/test_speech.py

`--check` reads the clips, recipe hashes and game index without writing any
of them. No voice model is needed. Missing files, invalid audio formats,
unreadable samples, stale recipes and mismatched index entries fail the
check. A full check also reports unused clips and recipes. The recipes
describe how clips were built. They cannot detect a different valid recording
substituted for the original. Level, speed, clipping and pause warnings
remain listening suggestions.

Use `--list` to see the selected lines. Listing, checking, building and
`verify.py` accept the same line IDs, `voice/id` pairs and `voice/` prefixes,
including staff stories. Unknown selectors fail even alongside valid ones.
The transcription tool compares against displayed words. Only synthesis
uses the optional pronunciation spelling. Run `--check` before transcription.

## Model, versions, licenses

| What | Version | Source | License |
| ---- | ------- | ------ | ------- |
| Kokoro-82M weights, ONNX export `kokoro-v1.0.onnx` (sha256 `7d5df8ec...36a6c5`) | v1.0 | https://huggingface.co/hexgrad/Kokoro-82M, file from https://github.com/thewh1teagle/kokoro-onnx/releases/tag/model-files-v1.0 | Apache 2.0 |
| Kokoro voice packs `voices-v1.0.bin` (sha256 `bca610b8...1fbf7d`) | v1.0 | same (the voices are the `voices/*.pt` of the Kokoro-82M repository, listed in its VOICES.md) | Apache 2.0 (the repository's license) |
| `kokoro-onnx` (runs the model) | 0.6.1 | https://github.com/thewh1teagle/kokoro-onnx | MIT |
| `onnxruntime` | 1.32.0 | https://onnxruntime.ai | MIT |
| `phonemizer` + `espeakng-loader` (text to phonemes, with eSpeak NG) | 3.6.0, 0.2.4 | https://github.com/bootphon/phonemizer, https://github.com/espeak-ng/espeak-ng | GPL 3 or later |
| `numpy`, `scipy`, `soundfile` | 2.5.5, 1.18.1, 0.14.0 | PyPI | BSD |

The full sha256 sums are in `build.py` (`MODEL_FILES`), which checks them.

What that means for shipping the clips (read on 2026-12-07; this is a
reading of the published licenses, not legal advice):

- The model card says the weights are Apache 2.0, that the model "can be
  deployed anywhere from production environments to personal projects", and
  that it was "trained exclusively on permissive/non-copyrighted audio data"
  (public domain audio, Apache/MIT audio, and synthetic audio from large
  providers' TTS; no voice clones). Apache 2.0 puts no restriction on what
  is made with the model, so the generated audio may be shipped and sold.
- The voices are not separate datasets with their own terms (unlike Piper's,
  whose licenses vary by dataset): they are style vectors published in the
  same repository under the same license.
- The model card lists two CC BY datasets in the training data and asks for
  attribution: Koniwa `tnc` (CC BY 3.0, https://github.com/koniwa/koniwa)
  and SIWIS (CC BY 4.0, https://datashare.ed.ac.uk/handle/10283/2353). The
  game's credits should say: "Voices generated with Kokoro-82M (Apache 2.0),
  whose training data includes Koniwa (CC BY 3.0) and SIWIS (CC BY 4.0)."
- phonemizer and eSpeak NG are GPL, but they are tools run on the
  developer's machine to turn text into phonemes. No part of them is in the
  clips or in the game, so the GPL does not reach the game.
- Nothing here is distributed with the game: not the model, not the voices,
  not the tools. Only the `.ogg` files and `index.json`.

## Voices

| Voice | Kokoro voice | Who |
| ----- | ------------ | --- |
| `m1`, `m2`, `m3` | `am_michael`, `am_fenrir`, `am_puck` (American) | adult men |
| `f1`, `f2`, `f3` | `af_heart`, `af_bella` (American), `bf_emma` (British) | adult women |
| `old_m` | `bm_fable` (British), a little slower | older men |
| `old_f` | `bf_isabella` (British), a little slower | older women |
| `dave` | `bm_george` (British) | Dave, the park manager |
| `paula` | `af_sarah` (American) | Paula, the head paleontologist |

Staff speak with `f1` or `m2` by their body. Dave and Paula have their own recordings.
Most seniors use American English guest recordings at a slightly slower pace.
Each guest keeps their voice and pitch variation for the visit.

The two child banks (`boy` and `girl`) use performances from `m3` and `f2`.
The build raises pitch and vocal resonance separately and preserves the timing
of the words. Rebuilding them requires FFmpeg with the rubberband filter.
With the source clips present, `build.py boy/ girl/` rebuilds these banks
without loading the speech model.

Kokoro is weaker on very short lines (its voice notes say under 10 to 20
phonemes): keep lines to a full short sentence.

## Staff characters

The people with a story who work inside the buildings are not in
`lines.json`: `build.py` reads `assets/staff/*.json` (the same files the game
reads, see `assets/staff/story.json`) and gives each character a voice and
group of its own, `c_<id>`, and one line per node of its dialog tree,
`st_<id>_<node>`. A character names a Kokoro voice (`voice`), may blend a
second into it (`"mix": "af_heart:0.4"` is 60% of the first and 40% of the
second style) and has its own `speed`. British voices (`b...`) are spoken as
en-gb. Changing a line's text or the voice rebuilds only that character's
clips. These lines are several sentences long: about 8 clips a minute.

## Adding a line

Another wording of an existing line needs no code: add it as `<id>_v2`,
`<id>_v3`... (same group) and rebuild. The game finds the wordings by that
suffix and takes turns with them (`Index.pick` in
`src/game/advisers/speech.zig`). The text shown on screen is read from the
index, so it is always what is spoken. Guest lines are made in all ten guest
voices: three wordings of a line are about 30 clips and 0.5 MB.

A new line needs `lines.json`, a rebuild and the code that asks for it, all in
`src/game/advisers/speech.zig`: guest remarks through `Index.talk` (urgent
needs, `thoughtFor` and the topics it adds), Dave's and Paula's advice through
`Index.advice` and `dave_lines`, staff greetings through `staff`. Run
`build.py --check` and `test_speech.py` afterward: a line missing a clip in
one of its voices fails the check.
