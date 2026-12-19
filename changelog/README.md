# Unreleased changes

Each change that a gem user can notice writes its entry in a file of its own under `changelog/unreleased/`, never in `CHANGELOG.md`.
Pull requests that all added a line under `## [Unreleased]` changed the same lines, so every merge of one made the others conflict.
A file of its own changes no line that another pull request changes.

- Name the file after the branch, with `/` written as `-`: the branch `claude/fix-scopes` writes `changelog/unreleased/claude-fix-scopes.md`.
  Two pull requests then never write the same file.
- Write the entry as `CHANGELOG.md` writes one: a list item that starts with `- `, with any further lines indented under it.
  A file may hold more than one item.
- A later change to the same unreleased entry edits the file that holds it.
  The entries `CHANGELOG.md` holds under `## [Unreleased]` from before these files are edited where they are.

`bin/changelog check` checks every file and prints the notes the next release would get.
The release commit runs `bin/changelog release VERSION`, which moves the entries into `## [VERSION]` of `CHANGELOG.md`, newest first, and deletes the files.
`docs/releasing.md` has the steps.
