---
name: update-readme
description: "Write or refresh the project's README as a front page on GitHub or GitLab: pitch, one-command install, working examples, every fact checked. Use when the user asks to create, update, rewrite or improve the README."
argument-hint: "[path to project or README] [focus, e.g. 'installation only']"
---

Bring the README of the current project (or the path in the arguments) up to date. A README is the project's **front page**: someone who lands on the repo learns what it does for them, gets it running and sees it work, all within the first screen or two, and every claim on the page is shown, not just stated. Every fact is checked against the code. If the arguments name a focus, limit the changes to that and leave the rest alone.

## Home repos

A **home repo** holds other projects as git repos of their own, in top-level folders its `.gitignore` ignores. List them from the repo root:

```bash
for d in */; do [ -e "$d.git" ] && git check-ignore -q "$d" && echo "${d%/}"; done
```

When that lists any, run every step below once per repo: the home repo and each sub-project, working from inside that repo's folder and following its own `AGENTS.md` or `CLAUDE.md`. Update the sub-projects first, then the home repo: its README describes them, so it takes their facts from the READMEs just checked. When the arguments name a path, run only in the repo that holds it. Report under one heading per repo.

Done when the report covers the home repo and every sub-project.

## 1. Survey the project

Read before writing. Gather, from the files rather than from memory:

- **What it is:** the existing README, package manifests (`package.json`, `pyproject.toml`, `Cargo.toml`, `go.mod`, `*.csproj`, `pom.xml`, ...), entry points, and any `docs/`, `GLOSSARY.md`, ADRs or `AGENTS.md` / `CLAUDE.md`.
- **How to run it:** declared scripts and tasks (`scripts`, `Makefile`, `justfile`, `Taskfile`), install scripts, Dockerfiles and compose files, required runtimes and their versions, environment variables (`.env.example`, config loaders, `process.env` / `os.environ` reads).
- **How it is built and tested:** CI files (`.github/workflows/`, `.gitlab-ci.yml`), test and lint commands, release tooling.
- **Where it lives:** `git remote -v` gives the host (GitHub or GitLab) and `owner/repo` for links and badges; the default branch; a docs site or homepage URL; `LICENSE` (and any per-folder licences), `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `SECURITY.md`, `CHANGELOG.md`.
- **Who drives it:** whether people or AI agents (through an MCP server, SDK or CLI) are meant to use it.
- **Visuals:** logos, header images, screenshots, diagrams or GIFs already in the repo, and whether each has a dark-mode twin.

Done when you can say in one sentence what the project does for its reader, and give the exact commands to install it, prove it works and test it.

## 2. Plan the sections

Use the sections below in this order, **including only those the project gives you real content for**. A small script needs a title, a pitch, install, usage and license; a tool, library or app needs most of the list. Never invent features, commands, versions, URLs, numbers or images.

1. **Header:** the project name as `# H1`, or an existing header image in its place (light and dark variants in a `<picture>` element when both exist). Then the tagline: one bold line on what it gives the reader. Then a single row of links to where readers go next (website, docs, key guides, licence), separated by ` · `. Badges, if any, go here too, and only ones that resolve: CI status, licence, package version, coverage. Use the host's URL format (GitHub Actions: `https://github.com/<owner>/<repo>/actions/workflows/<file>/badge.svg`; GitLab: `https://gitlab.com/<ns>/<project>/badges/<branch>/pipeline.svg`).
2. **Pitch:** one or two short paragraphs in the reader's terms: the problem they have and what this does about it. Name requirements and limits plainly (Linux only, no root needed).
3. **Install:** the single shortest install command first, then one sentence on what it needs and what it sets up, then a **Try it** command whose output proves the install works. Put per-platform or alternative installs after that, or behind a link.
4. **Connect your agent:** only for a project agents use. A fenced `text` block the reader pastes into their agent: install, connect, and prove it works by running one thing and showing the output. Include any credential rule the agent must follow (read the saved credentials; never paste a key into chat or config).
5. **Quick start:** the shortest complete program or command sequence that does the core thing, in the primary language. Equivalents in other languages go in collapsed `<details>` blocks. Close with one line on how to configure it outside the default case (the env vars to set, say), plus links to each SDK's or tool's reference.
6. **Use cases:** a bulleted list of what people use it for, each a bold name, one sentence, and the command or call that does it in backticks.
7. **Capabilities:** one short subsection per capability, each a sentence and a minimal code example. Comments in the example show results inline (`// 0`, `# hello`). This replaces a bare feature list: each claim is backed by code that does it.
8. **Concepts and choices:** the one or two ideas a user must grasp (lifecycle, modes, tiers, plans) as a table or an existing diagram, with what each option needs and what happens when that need isn't met. Cite numbers only with a link to where they were measured.
9. **Configuration:** environment variables and config files as a table (name, default, meaning). When a docs site or `docs/` page already covers it, link there instead.
10. **Deployment variants:** server, cloud or fleet installs in a few lines each, linking to the full guide.
11. **Project structure, development, contributing:** for contributors, not the visitor. Link `CONTRIBUTING.md` or a development doc when one exists. When none does, keep it short: a table of the top-level folders when the layout isn't obvious, the build, test and lint commands, and a line on issues and PRs.
12. **Footer:** a closing row of links (docs, architecture, API reference, contributing), then the licence: name it and link the file, spelling out any split (core under one licence, SDKs under another). If there is no licence file, tell the user instead of writing one in.

A table of contents is rarely needed when the page follows this order. Add one by hand, with anchor links, only when the README still runs past about ten sections; GitLab's `[[_TOC_]]` shows as plain text on GitHub.

## 3. Write it

- **Keep what's good.** Update an existing README in place: keep hand-written prose, section anchors other pages may link to, and the file's name and casing (`README.md`, `Readme.md`, ...). Fix stale facts, fill gaps, reorder toward the plan above when it helps the reader. Create `README.md` at the project root only when none exists.
- **Show it working.** Prefer a runnable example with its output to a sentence describing a feature. Every example is complete (imports, setup and cleanup) and short enough to read at a glance.
- **Link out for depth.** The README is a front page; full guides, references and edge cases live in `docs/` or on the docs site and get one line plus a link here.
- **Portable Markdown.** Stick to what renders the same on GitHub and GitLab: fenced code blocks with a language tag, tables, relative links to repo files, `<details>` for optional content, `<picture>` with `prefers-color-scheme` for light and dark images, `<p align="center">` for a header, Mermaid for diagrams, and alerts (`> [!NOTE]`, `> [!WARNING]`) sparingly.
- **Readers first.** Short paragraphs, imperative steps, one idea per bullet. Every command must be copy-pasteable as written, with placeholders marked as `<like-this>`.
- **Placeholders for anything private.** Show tokens, internal hostnames and personal details as `<like-this>` placeholders, never as the real values from config files.

## 4. Verify

- Every command and script you mention exists in the repo (or is a standard tool), with the flags you show.
- Every relative link and image path points at a file that exists, every `#anchor` matches a heading, and every external link in the header and footer resolves.
- Every output shown in an example comment is what the code really prints.
- Versions, env var names and defaults match the code.
- Badges point at real workflows/branches for this repo.

Done when every check above passes; fix anything that doesn't before reporting.

## 5. Recommend images

A front page with a few purposeful images reads faster than text alone. The page links only images that exist; for the ones it lacks, draw up a **shot list** for the user. Look for these gaps:

- **Header:** a wide banner with the name and tagline, in light and dark variants for the `<picture>` element.
- **Concept diagram:** the lifecycle, states, tiers or data flow from section 2's concepts, drawn as one image. A Mermaid block can stand in until it exists.
- **Product in use:** a screenshot or short GIF of the UI, terminal session or output a new user should expect.
- **Section icons:** one small, matching icon (about 48 px) beside each capability heading.
- **Agent buttons:** "Add to <agent>" badges beside the agent setup, for a project agents use.
- **Divider:** a thin rule above the footer, in light and dark.

For each image you recommend, give its path (e.g. `.github/assets/header-dark.png`), size, whether it needs a dark twin, the section it goes in and what it shows in one sentence. Recommend only images the page has a real place for: a small script needs none.

Then write the **prompts** that make the set: one **style line** first (palette, line weight, mood, one recurring motif or mascot), shared by every image so they match, then one prompt per image for an image generator. Each prompt names the subject, composition, aspect ratio and size, background (transparent for icons, solid for banners and dividers), and the exact text to render, if any, in quotes. Write a dark twin's prompt as the light prompt plus the palette swap. A screenshot or GIF of the real product is captured, not generated: give the steps to record it instead (window size, commands to run, what must be on screen).

## 6. Report

Don't commit. Tell the user in a few lines: sections added, sections changed, facts you corrected, anything you couldn't confirm from the repo (such as a missing license or an undocumented env var) for them to fill in, and the shot list with its prompts.
