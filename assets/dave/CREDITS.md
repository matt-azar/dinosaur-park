# Dave's question model

`words.bin` and `head.bin` are built by `tools/dave/` (see CLAUDE.md, "Asking the manager").

- `words.bin`: word vectors distilled by `tools/dave/embed.py` from the sentence-embedding model
  **mxbai-embed-large-v1** by Mixedbread (Apache License 2.0,
  https://huggingface.co/mixedbread-ai/mxbai-embed-large-v1): each word was passed alone through
  the model, and the outputs were reduced to 128 dimensions with PCA and stored as bytes. The
  model itself is not shipped or used at run time.
- The word list is the commonest English words from the `wordfreq` package (Apache License 2.0;
  its data draws on several corpora, see https://github.com/rspeer/wordfreq), plus the words of
  the game's own names and of `tools/dave/questions.py`.
- `head.bin`: a classifier trained by `tools/dave/build.py` only on the questions in
  `tools/dave/questions.py`, which are our own.
