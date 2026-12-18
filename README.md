# .github

Default community health files for the [IWF Web Solutions](https://github.com/iwf-web) GitHub organization. Every repo in the org that does not define its own picks these up: `CODE_OF_CONDUCT.md`, `CONTRIBUTING.md`, `SECURITY.md`, `SUPPORT.md`, `FEATURE_OR_BUG.md`, issue templates, PR template, `CODEOWNERS`.

The org profile page at [github.com/iwf-web](https://github.com/iwf-web) is rendered from [`profile/README.md`](./profile/README.md).

[![License](https://img.shields.io/github/license/iwf-web/.github)](LICENSE.txt)
[![Contributor Covenant](https://img.shields.io/badge/Contributor%20Covenant-2.0-4baaaa.svg)](CODE_OF_CONDUCT.md)

## Blog post workflow

[`.github/workflows/blog-post-workflow.yml`](./.github/workflows/blog-post-workflow.yml) runs daily at 00:00 UTC, scrapes the [IWF blog sitemap](https://www.iwf.ch/sitemaps-1-section-blog-1-sitemap.xml), and refreshes the "Latest from Our Blog" section of `profile/README.md` between its `<!-- BLOG-POST-LIST:START -->` / `<!-- BLOG-POST-LIST:END -->` markers. `iwf.ch` exposes no RSS/Atom, so this repo hosts a custom sitemap → `<title>` → Markdown bridge in [`.github/scripts/update-blog-posts.ts`](./.github/scripts/update-blog-posts.ts) (TypeScript, run directly by Node 24's native type-stripping; zero runtime deps).

### Running it manually

Pick one:

**1. GitHub UI** — Actions tab → "Latest blog post workflow" → Run workflow. Uses the `env:` block from the YAML.

**2. `gh` CLI**

```bash
gh workflow run "Latest blog post workflow" --repo iwf-web/.github
gh run watch --repo iwf-web/.github
```

**3. Local** — `SITEMAP_URL` and `README_PATH` have no script-side default, so pass them as env:

```bash
SITEMAP_URL="https://www.iwf.ch/sitemaps-1-section-blog-1-sitemap.xml" \
README_PATH="profile/README.md" \
node .github/scripts/update-blog-posts.ts
```

Optional overrides: `MAX_POSTS` (default `5`), `MARKER_START`, `MARKER_END`, `TITLE_SUFFIX_RE`.

See [`AGENTS.md`](./AGENTS.md) for architecture notes and the migration plan for when `iwf.ch` ships a real feed (at which point this bridge gets replaced by [`gautamkrishnar/blog-post-workflow`](https://github.com/gautamkrishnar/blog-post-workflow)).

## Shared workflows

[`.github/workflows/`](.github/workflows) holds the workflows that are the same in every repository. A repository only keeps a small file with the triggers, the permissions and the secrets, which calls them:

```yaml
jobs:
  label:
    uses: iwf-web/.github/.github/workflows/label.yml@main
```

| Workflow | What it does |
| --- | --- |
| `label.yml` | labels pull requests by the repository's `.github/labeler.yml`, from forks too |
| `stale.yml` | marks and closes what waits for its author: only with the label `awaiting-feedback` or `awaiting-answers`, which you set by hand. It goes away when the author comments |
| `dependabot-validate.yml` | checks `.github/dependabot.yml`, with the result in the job summary |
| `dependabot-automerge.yml` | approves Dependabot's minor and patch updates and merges them once the tests pass. Not in private repositories, which have no branch rules |
| `dockerhub-description.yml` | copies the README to Docker Hub |

[`keepalive.yml`](.github/workflows/keepalive.yml) runs only here, once a day: GitHub switches a repository's scheduled workflows off after 60 days without activity, and it switches them back on in every repository of the organization, so no repository needs a keepalive commit of its own. After 50 days without a commit, it also pushes an empty commit here, or it would switch itself off.

[`actions/scripts/`](actions/scripts) puts the shared scripts on the `PATH` of a job: `uses: iwf-web/.github/actions/scripts@main`, then for example `summarize-step.sh "Lint" pnpm run lint`. `docker-hub-tags.sh <repository>` prints the tags of a Docker Hub repository grouped by the image they point to, as JSON, so a build can pick the upstream versions to follow, or with `--allow-missing` see which versions of its own image are already published (`[]` when the image does not exist yet); `docker-hub-tags.sh --help` lists the options. It reads Docker Hub without a login, which returns at most 1000 tags, so it cannot read repositories with more, such as the official `php` image.

For a new repository, the small files are in [`workflow-templates/`](workflow-templates): GitHub offers them there under Actions > New workflow. They are copied once, so a new trigger, permission or secret has to be added to the template and to every repository.

A change here reaches every repository with its next run. A called workflow never gets more permissions than the small file grants.

## Rulesets

Rulesets for a whole organization need a paid plan, so each public repository has its own. [`rulesets/`](rulesets) holds them once: one JSON file per ruleset, and [`repos.json`](rulesets/repos.json) says which repository gets which.

| File | Branch | Rules | Who can bypass |
| --- | --- | --- | --- |
| `not-deletable` | `main`, `develop` | no deletion | nobody |
| `develop` | `develop` | pull request with one approval by a code owner, no force-push, code scanning, code quality | maintainers, `@iwf-web/CI` |
| `main` | `main` | pull request without approval, no force-push, code scanning, code quality | nobody |
| `tests` | `main`, `develop` | the jobs listed as `checks` in `repos.json` must pass | maintainers, `@iwf-web/CI` |
| `only-main*` | `main`, in a repository without `develop` | like `develop` and `not-deletable` | like `develop` and `not-deletable` |

`main` does not ask for a code owner: nobody can approve their own pull request, so a release would be stuck as soon as it changes a file that `@iwf-web/CI` owns too.

```bash
rulesets/rulesets.sh diff                  # compare every repository, changes nothing
rulesets/rulesets.sh apply <repository>    # write the differences
```

`checks` holds the job names exactly as a pull request shows them. Change them together with the workflow: a name that no longer exists blocks every pull request, and a new job is not required until it is listed. Without `checks`, Dependabot's updates merge before the tests have finished.

It needs the [GitHub CLI](https://cli.github.com/), `jq` and admin access to the repositories. A ruleset that is not in `repos.json` is reported, never deleted.

## Actions policy

GitHub blocks `pull_request_target` in public repositories unless a policy allows it. [`policies/pull-request-target.json`](policies/pull-request-target.json) allows it for `label.yml`: with `pull_request`, a fork's pull request gets no write access and stays without labels.

```bash
gh auth refresh -h github.com -s admin:org    # once, the policy belongs to the organization
policies/policies.sh diff                     # compare, changes nothing
policies/policies.sh apply                    # write the differences
gh auth refresh -h github.com -r admin:org    # take the right away again
```

## Labels

[`labels/labels.json`](labels/labels.json) holds the labels that every repository has. The script asks GitHub for the repositories, so a new one is included without adding it anywhere; archived ones and forks are left out.

```bash
labels/labels.sh diff                  # compare every repository, changes nothing
labels/labels.sh apply <repository>    # create and update, without a name everywhere
```

Run it for every new repository: Dependabot does not create the label `dependabot :robot:` from `dependabot.yml`, it complains that it is missing.

It never deletes a label: a repository can have more of its own, for example those in its `.github/labeler.yml`.

## Linting

```bash
pnpm install
pnpm lint        # check
pnpm lint:fix    # auto-fix
```

ESLint via the shared [`@iwf-web/eslint-coding-standard`](https://www.npmjs.com/package/@iwf-web/eslint-coding-standard) preset.

## Contributing

Please read [CONTRIBUTING.md](CONTRIBUTING.md) for details on our code of conduct and the process for submitting pull requests.

This project uses [Conventional Commits](https://www.conventionalcommits.org/).

## Authors

### Special thanks for all the people who had helped this project so far

- **Manuele** - [D3strukt0r](https://github.com/D3strukt0r)

See also the full list of [contributors][gh-contributors] who participated in this project.

### I would like to join this list. How can I help the project?

We're currently looking for contributions for the following:

- [ ] Bug fixes
- [ ] Translations
- [ ] etc...

For more information, please refer to our [CONTRIBUTING.md](CONTRIBUTING.md) guide.

## License

This project is licensed under the MIT License - see the [LICENSE.txt](LICENSE.txt) file for details.

## Acknowledgments

This project currently uses no third-party libraries or copied code.

[gh-contributors]: https://github.com/iwf-web/.github/contributors
