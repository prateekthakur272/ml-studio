# git

Read-only Git for the editor: branch, ahead/behind, changed files (staged/unstaged, renames, conflicts), and a
file's text at HEAD. Runs the user's `git` through `crates/supervisor` with prompts and optional locks off;
paths handed to Git are checked so they cannot look like options. It never changes a repository.
