# Acceptance checklist

A gate's value is that it goes red. This file is the checklist we run against a site or service **before** saying "it's done" — the list of judges, the command that decides each one, and the shape of the fake green it is there to catch.

Copy it. Delete the rows that do not apply. Do not delete the third column: the failure mode is the reason the row exists.

| # | 判据 (what must be true) | 怎么跑 (the command that decides it) | 假绿长什么样 (the failure this catches) |
|--:|:--|:--|:--|
| 1 | The exit code you read is the command's, not the pipe's | `cmd; echo $?` — never `cmd \| tail -n; echo $?` (that is `tail`'s status, always 0) | Build "passed" for six days because a pipe swallowed the failure (`PIPESTATUS` was never read) |
| 2 | The artifact is newer than the source | build, then compare mtimes: `find dist -newer src -maxdepth 1` | Reporting on a stale `dist/` left over from a previous run |
| 3 | The artifact's inventory matches the sitemap | `grep -o '<loc>' dist/sitemap-0.xml \| wc -l` vs count of `dist/**/*.html` | Sitemap lists 72 URLs while 68 files exist: three routes silently not built |
| 4 | The tree you built from is the tree you reviewed | `git status --porcelain` must be empty | Deploying uncommitted local edits, then reviewing the commit |
| 5 | Each assertion has been seen to fail at least once | break one input on purpose, confirm the gate exits non-zero, restore | "All green" on a gate whose condition can never be false — decoration, not verification |
| 6 | The gate fails closed on an empty input | run it against an empty directory; it must exit non-zero | A scanner that finds nothing and reports success because it had nothing to scan |
| 7 | The deployed bytes are the built bytes | `curl -sS --compressed "$URL" \| sha256sum` vs `sha256sum dist/.../index.html`, 3–5 pages | "Deploy succeeded" while the edge served the previous build (cache, edge rewrite, wrong branch) |
| 8 | Version and date claims come from a run | grep every version string, confirm a run log dated after it | A page pinned to `v0.19.0` that has never been executed on `v0.19.0` |
| 9 | The copy matches the switch | every claim in the UI maps to a config flag; flip the flag and re-read the copy | Privacy page says "no analytics" while the analytics tag sits in the same HTML |
| 10 | Numbers on the page are computed, not typed | grep the number's source file, change it, rebuild, confirm the page moved | A count that was right once and is now off by two, quoted in three places |

## How to use it

1. **Run the rows you can automate** (`scripts/acceptance.sh` does 1–3, 4, 6, and 7 when a URL is given).
2. **Do the rest by hand**, in one sitting, before you say the word "done". Rows 5, 8, 9, 10 cannot be automated honestly — they need a person breaking something on purpose.
3. **Record the run**: date, environment, and the verdict per row. A checklist with no run record is a wish list.

## The one rule behind all ten

**A judge you have never seen go red is not a judge.** Every row above exists because we shipped something that looked verified and was not. If a row has been green for months, break it on purpose and watch it: that is the only maintenance this file needs.
