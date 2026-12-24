# What does renaming a GitHub repo keep working?

Question (#53): if `mookeyj79/Claude-Sandbox` is renamed `mookeyj79/Agent-Sandbox`, what keeps working through GitHub's redirect, for how long, and what breaks if a new repo later takes the old name?

Researched 2026-12-04.

## Answer

Nearly everything keeps working, with no expiry, **as long as no repo named `mookeyj79/Claude-Sandbox` is created again**. That covers git clone/fetch/pull/push on the old URL, web links (issues, PRs, blobs, badges, releases), the REST API and `gh`. The raw.githubusercontent.com install one-liners also kept working in our test, though GitHub's docs don't mention raw URLs. Two things are not redirected:

- **GitHub Pages:** this repo has none.
- **Actions referenced as `uses: owner/repo@ref`:** this repo publishes no action.

Recreating the old name permanently deletes every redirect. Nobody but `mookeyj79` can create a repo under `mookeyj79/`, so this risk comes only from the owner, for example by forking or making a new repo called `Claude-Sandbox`.

## What GitHub documents

| Claim | Source |
|---|---|
| After a rename, "all existing information, with the exception of project site URLs, is automatically redirected to the new name", including issues, wikis, stars and followers. | [Renaming a repository](https://docs.github.com/en/repositories/creating-and-managing-repositories/renaming-a-repository) |
| "all `git clone`, `git fetch`, or `git push` operations targeting the previous location will continue to function as if made on the new location." | same |
| "GitHub will not redirect calls to an action hosted by a renamed repository"; workflows using it fail with `repository not found`. | same |
| "do not reuse the original name of the renamed repository. If you do, redirects to the renamed repository will no longer work." | same |
| Creating a repo or fork at the old location means "the redirects ... will be permanently deleted". GitHub also "strongly recommend[s] updating any existing local clones" with `git remote set-url origin NEW_URL`. | [Transferring a repository](https://docs.github.com/en/repositories/creating-and-managing-repositories/transferring-a-repository) (the same redirect mechanism) |
| Redirects cover renames, account renames and transfers, including "all Git clone, fetch, and push requests". No expiry is stated (post from 2013, updated 2019). | [Repository redirects are here!](https://github.blog/news-insights/repository-redirects-are-here/) |
| The API has redirected old repo names for all consumers since 2015-07-21, with "either a `301` or `307`" depending on the request. Before that, old names returned 404. | [API changelog 2015-04-17](https://developer.github.com/changes/2015-04-17-preview-repository-redirects/), [2015-05-26](https://developer.github.com/changes/2015-05-26-repository-redirects-are-coming/) |
| API clients "should follow the redirect". After a 301 they should also update their code to use the new URL. | [REST API best practices](https://docs.github.com/en/rest/using-the-rest-api/best-practices-for-using-the-rest-api) |

**How long:** no GitHub source gives a time limit. The redirect lasts until the old name is taken again.

## What we observed

The docs say nothing about raw URLs, archives or the exact web routes. To check those, we tested `facebook/jest`, which was transferred to `jestjs/jest` and uses the same redirect mechanism, on 2026-12-04:

| Request on the old name | Result |
|---|---|
| `git ls-remote` / `git clone https://github.com/facebook/jest.git` | Works. The clone's `origin` stays the **old** URL, because git doesn't rewrite it. |
| `https://raw.githubusercontent.com/facebook/jest/main/README.md` | **200, served directly** with no redirect |
| `codeload.github.com/facebook/jest/tar.gz/...` | 200 directly |
| `github.com/facebook/jest`, `/blob/...`, `/pull/1`, `/issues` (list), `/releases/latest`, `/archive/...`, `/actions/workflows/*.yml/badge.svg` | 301 to `jestjs/jest/...` |
| `github.com/facebook/jest/issues/<n>` (logged out, no trailing slash) | **404**. With a trailing slash (`/issues/<n>/`) it gave a 301. |
| `api.github.com/repos/facebook/jest[/contents/...\|/tarball/...]` | 301 to `api.github.com/repositories/<id>/...` (by repo ID, not by the new name) |
| `gh repo view facebook/jest`, `gh issue view 1 --repo facebook/jest`, `gh api repos/facebook/jest` | Work and resolve to `jestjs/jest` |

These caveats come from the test, not from GitHub's docs:

- **Individual issue links:** the anonymous 404 on `/issues/<n>` contradicts the docs' "issues are redirected". It may be specific to logged-out requests to the new issues UI. Treat old issue links as *probably* working in a signed-in browser, and only `gh issue view N --repo old/name` as confirmed.
- **API redirects:** the target is `/repositories/<id>`, so a client that doesn't follow redirects (for example `curl` without `-L`) gets a 301 body, not data.

## Each use of the old name in this repo

| Where | Use | After the rename (old name not reused) |
|---|---|---|
| `README.md:49`, `install.ps1:4` | `irm https://raw.githubusercontent.com/mookeyj79/Claude-Sandbox/main/install.ps1` | Works (raw is served directly; `irm` follows redirects anyway). Not documented, only observed. |
| `README.md:55`, `install.sh:6` | `curl -fsSL https://raw.githubusercontent.com/.../install.sh \| bash` | Works (same; `-L` follows redirects) |
| `install.sh:35`, `install.ps1:36` | `REPO` default `https://github.com/mookeyj79/Claude-Sandbox.git`, used for `git clone` | Works. New clones keep the old URL as `origin`. |
| `install.sh:204`, `install.ps1:118` | `git -C $DIR pull --ff-only` on existing clones | Works through the git redirect, indefinitely |
| `README.md:124,185,315` | Manual `git clone https://github.com/mookeyj79/Claude-Sandbox.git` | Works |
| `claude-sandbox.sh:211`, `claude-sandbox.ps1:53` | `sbx skills add mookeyj79/Claude-Sandbox --skill <name>` (owner/repo shorthand) | Very likely works. `sbx` turns the shorthand into a GitHub fetch, and every GitHub fetch path we tested (git, codeload, API with redirects followed) resolves. Unverified: `sbx` isn't installed here, and `docs/sbx-cli.md` doesn't say *how* it fetches. If it calls the API without following redirects, it would fail. Test once after the rename. |
| `sbx skills update` (daily refresh) | Re-downloads from the repo each skill was **installed** from, so it keeps the old name for existing installs | Same as above. It keeps using the old name until the skill is re-added under the new one. |
| `~/.claude-sandbox-skills-added` | Records `mookeyj79/Claude-Sandbox`-sourced skills by bare skill name only | Unaffected |
| `README.md:3-4` | Actions badge and workflow links | Work (301) |
| `README.md:503` | `https://github.com/mookeyj79/Claude-Sandbox/issues` | Works (301) |
| `sandbox/setup.sh:132` | `.../blob/main/NETWORK-POLICY.md` link written into the sandbox's CLAUDE.md | Works (301) |
| `docs/sbx-cli.md:46`, `tests/skill-sync.Tests.ps1:25-26` | The old name as literal example and test text | No runtime effect. Update them when the code changes. |
| `install.sh:201` default dir `$HOME/Claude-Sandbox`, the `claude-sandbox` wrapper names, `CLAUDE_SANDBOX_*` env vars | Local names | Not affected by a GitHub rename. Renaming them is a separate decision. |
| Outside this repo: AI-Environment `AGENTS.md:29-30`, TaskMaster `README.md:3` | Clone URL and link | Work (redirect) |
| GitHub Pages | None (`has_pages: false`) | n/a |
| Published Action (`uses:`) | None | n/a |

## If a new repo later takes the old name

Per the docs above, all redirects are **permanently deleted**, and the old URLs then point at the new repo:

- Existing clones whose `origin` is the old URL would `git pull` from the new repo. `pull --ff-only` would fail on unrelated history, or worse, fast-forward if the new repo shares history (a fork, for example).
- The raw one-liners would run whatever `install.sh`/`install.ps1` the new repo holds, or 404.
- `sbx skills add`/`update` on the old shorthand would install skills from the new repo, or fail.
- Issue, PR, badge and API links would point at the new repo's objects or 404.

Only the owner can create `mookeyj79/Claude-Sandbox`, so the defence is simple: never reuse the name. Also update the URLs in code and docs soon after the rename, so nothing depends on the redirect long term:

- `REPO` defaults, README one-liners and clone commands, the `sbx skills add` argument
- `git remote set-url` for existing clones, which the installer could do itself when it finds the old URL
- re-adding skills under the new name so `sbx skills update` follows it
