# Getting started

## Run the app

There are no published installers yet. Build from source with Rust (stable), Flutter (Dart 3.14 or newer),
[uv](https://docs.astral.sh/uv/) and Python 3.12:

```sh
python3.12 scripts/dev.py setup runtime
python3 desktop-stable/scripts/dev.py setup
python3 desktop-stable/scripts/dev.py run
```

## Your first project

1. On the start page choose **New project** (⌘N, or Ctrl+N on Windows and Linux), give it a name and a location.
   The app creates a folder with the project's files. **Open Folder…** (⌘O) adds an existing folder instead.
2. **Import a model** (⌘I). The file is checked without running anything, then copied into the project.
3. Open the model to see its graph, then **Open in Playground** to run it on an input.
4. **Add dataset…** to read data from where it already is. Then **Runtime ▸ New Evaluation…** scores the model on it.

The project's Python environment is created the first time something needs it. That takes the network once, and the
progress is shown in the status bar.

## Next steps

- [User manual](user-manual.md)
- [Features](features.md)
- [Keyboard shortcuts](keyboard-shortcuts.md)
