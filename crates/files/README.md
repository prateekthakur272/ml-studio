# files

A project's files for the editor: list, read, write (whole-or-nothing, with a conflict check against the
modification time), create, rename, delete, quick open by file name, text search, change watching.
Every path is relative to the project folder and checked: no `..`, no absolute paths, no way out through a
symbolic link. Tool folders (`.git`, `.venv`, `node_modules`, caches, `.mlstudio`) are hidden and not searched;
`.gitignore` is honoured by search. Nothing here runs a program.
