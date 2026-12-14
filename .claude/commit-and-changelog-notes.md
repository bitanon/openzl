# Commit and CHANGELOG: notes for openzl

Read with the shared `commit-and-changelog` skill
(<https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/commit-and-changelog/SKILL.md>,
or `../agent-skills/plugins/dart/skills/commit-and-changelog/SKILL.md`), which
sets the CHANGELOG shape for every repository. These notes add only what it
cannot know.

- **Breaking:** a frame that decoded before and is now rejected, a changed
  exception type, or a removed graph or option. Name the frame versions or
  graphs affected.
- **Improvements:** different bytes from the encoder (another graph,
  smaller frames) that every decoder still reads. Say which inputs
  compress differently, and by how much.
- **Always call out** changes to the accepted frame versions, supported
  graphs and transforms, graph defaults, checksum behavior, output limits
  and stream buffering.
- **No entry** for `tool/reference.c` or its selector numbers: they are
  development-only.
