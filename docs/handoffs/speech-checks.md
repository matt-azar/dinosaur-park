# Read-only spoken dialog checks

Status: done

## Done

Codex@cloud-35d9 claimed item-28 in `a7611847` and extended the claim for manifest cleanup in `5c918069`.

- `392bd619` shares the dialog catalog between the builder and transcriber, rejects unknown selectors, separates validation from generation, and documents [speech checks](../../tools/speech/README.md#checking-the-shipped-dialog).
- `12c5e849` removes nine unused Rosalind recipes. Neither the staff data nor the game index nor the recorded clips contain that character.
- `7a16f710` adds six tests from the speechtests subagent and six more covering staff lines, unused entries, formats, selection and absent folders.
- `559bf103` records the audit and test results.

## Measured

Before, `--check notarealclip` returned success after measuring 3,662 clips. The first full read-only check caught exactly nine unused recipes. After cleanup the library passed with 3,662 clips (572 from staff stories), 77,204,591 bytes and about 11,397 seconds. The 10 level, rate and pause warnings were identical before and after. The index kept its inode, modification time and size. No audio or game assets changed.

## Choices made

Treat missing, unreadable or wrongly formatted audio and mismatched metadata as errors. Keep the existing listening suggestions advisory. Recipe hashes describe inputs and cannot establish that the recording says the expected words. Check displayed text in transcription and keep the pronunciation spelling for synthesis. A full build removes obsolete manifest entries even if no new audio is needed.

## Tests

- `uv run --with numpy --with scipy --with soundfile python -B tools/speech/test_speech.py` passed 12/12. Temporary Vorbis files and a stand-in for Whisper keep the tests offline.
- The same environment ran `tools/speech/build.py --check` on the full library and on `c_beatrix/st_beatrix_z` alone. Both `build.py --check notarealclip` and `verify.py notarealclip` failed with the unknown selector before loading a model.
- `tools/test/run_all.sh -j 4` passed 125/126 in 17 min 3 s, including `speechtest` and `audittest`. The only failure was `busfencetest`. Its result line matched the earlier pre-mission baseline at `7fc2f5c7` exactly.

## Left

- No transcription model or listening review was used. The ten advisory flags remain in the check output.
