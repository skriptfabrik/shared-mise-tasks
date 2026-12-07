# Shared mise tasks

Shared [mise](https://mise.jdx.dev) tasks, loaded by other repositories as
[remote tasks](https://mise.jdx.dev/tasks/toml-tasks.html#remote-tasks), so they are not copied
into each repository.

| Task                             | Description                                                   |
| -------------------------------- | ------------------------------------------------------------- |
| [`check:commits`](check/commits) | Checks commit messages like commitlint (Conventional Commits) |

## Usage

Reference a task by the commit SHA of a release, with the version in a comment, in the
`mise.toml` of a repository:

```toml
[tasks."check:commits"]
file = "git::https://github.com/skriptfabrik/shared-mise-tasks.git//check/commits?ref=33a88090b87929d3809b102c4b51d517e05ffcd0" # v1.0.0
```

mise runs the task without verifying a checksum, and a tag can be moved. The commit SHA makes sure
that a repository always runs the reviewed version of the task, like GitHub Actions pinned to a
SHA. Referencing the tag itself (`?ref=v1.0.0`) works as well.

Loading tasks from git is an
[experimental feature](https://mise.jdx.dev/configuration/settings.html#experimental) of mise.
Enable it in the `mise.toml` of the repository, so it works locally and in CI without further
setup (otherwise mise fails with ``loading task `check:commits` from a `git::` file is
experimental``):

```toml
[settings]
experimental = true
```

mise downloads the task on the first run and caches it per URL and ref in
`~/.cache/mise/remote-git-tasks-cache/`. Use the full commit SHA (short SHAs are not resolved) and
never a branch: a cached branch is not updated.

To let Renovate update the SHA and the version comment (or the tag), extend the preset of this
repository in the Renovate config:

```json
{
  "extends": ["github>skriptfabrik/shared-mise-tasks"]
}
```

## `check:commits`

Checks the commit messages of a revision range (default: `origin/main..HEAD`) like commitlint
with `@commitlint/config-conventional`, using only a POSIX shell and utilities (like grep and sed),
git and jq:

- the header has the form `type(scope)!: subject` (scope and `!` are optional) with one of the
  allowed types, and the subject starts lowercase and does not end with a period
- the header and body lines are at most 100 characters long, except for body lines with URLs and
  trailers like `Signed-off-by: Name <email>`
- if issue prefixes are configured, the message references an issue, e.g. `(#123)`

Merge commits, commits by bots and the messages commitlint ignores (`fixup!`, `squash!`, `amend!`,
`Revert`/`revert` and `Reapply`/`reapply`) are skipped.

jq is not part of every system (e.g. older macOS versions), so add it to the tools of the
repository (`jq = "1.8.2"` in the `[tools]` of the `mise.toml`) to let `mise install` provide it.

The task reads its options from `.mise/commits.json` in the repository it runs in. All options
are optional, and a missing or empty file means all defaults:

| Option          | Default                                        | Description                                                                                                                 |
| --------------- | ---------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------- |
| `types`         | the types of `@commitlint/config-conventional` | Allowed commit types                                                                                                        |
| `issuePrefixes` | `[]` (no reference required)                   | Prefixes of the issue references a message must contain, e.g. `["#"]` for `#123` or `["#", "WEB-"]` for `#123` or `WEB-123` |
| `ignoreBots`    | `true`                                         | Skip commits whose author name ends with `[bot]`                                                                            |
| `maxLineLength` | `100`                                          | Maximum length of the header and body lines                                                                                 |

As in commitlint, issue prefixes match in any case, and the part after the prefix may contain
letters, `_` and `-` before its final digits (e.g. `#INTERN-80`). Unknown options fail the task,
so typos are not ignored silently.

Example `.mise/commits.json`:

```json
{
  "issuePrefixes": ["#"]
}
```

In a GitHub Actions workflow, check the commits of a pull request without installing the tools of
the repository:

```yaml
- name: Checkout code
  uses: actions/checkout@v7
  with:
    fetch-depth: 0

- name: Setup mise
  uses: jdx/mise-action@v5
  with:
    install: false

- name: Check commit messages
  env:
    MISE_TASK_RUN_AUTO_INSTALL: false
  run: mise run check:commits ${{ github.event.pull_request.base.sha }}..${{ github.event.pull_request.head.sha }}
```

### Differences from commitlint

The task matches the results of commitlint for the recent history of the repositories it replaced
commitlint in, with one intended difference: it accepts breaking changes marked with `!`
(`feat!: …`), which commitlint rejects when a custom `parserPreset` sets `issuePrefixes`.

## Development

The [devcontainer](.devcontainer/devcontainer.json) installs mise and the tools of `mise.toml`;
outside of it, run `mise install` first.

```sh
mise run test    # tests the tasks (test/commits.sh)
mise run check   # checks commit messages, file formatting and shell scripts
mise run format  # formats files with dprint
```

Releases are tagged with [semantic versions](https://semver.org) (`vMAJOR.MINOR.PATCH`); a change
that rejects commit messages that were accepted before, or changes the options, is a major
release.
