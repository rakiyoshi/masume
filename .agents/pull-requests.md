# Pull requests

## Title

Use the [Conventional Commits](https://www.conventionalcommits.org/) format:

    <type>: <summary>

Use the same format for commit titles. PRs are squash-merged, and GitHub uses the commit title instead of the PR title when a PR has only one commit.

| Type | Use for |
|---|---|
| `feat` | A new feature or behavior for users |
| `fix` | A bug fix |
| `perf` | A performance improvement |
| `refactor` | A code change that does not change behavior |
| `docs` | Documentation only, including agent instructions |
| `test` | Tests only |
| `build` | Build scripts, packaging or dependencies |
| `ci` | CI configuration |
| `chore` | Maintenance that fits none of the above |

- Write the summary in English, in the imperative, starting in lower case, with no period at the end
- If more than one type fits, use the one that matters most to users. If the changes are unrelated, split the PR
- Mark a breaking change with `!`, such as a config file format that older configs cannot use, and explain it in the description

Examples:

- `feat: add a layout editor`
- `fix: correct position drift after snapping`
- `refactor: move drag detection into ZoneCore`
- `feat!: change the zone format in config.json`

## Description

Say what changed and why, and how it was tested. If something was not tested on a Mac, say so.
