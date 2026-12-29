# Dishpatch, cloud native: check questions

Questions about each phase of this project, with answers. The platform's own questions are in
[docs/aiops/questions.md](aiops/questions.md) and the EKS template's guides.

## Phase 0: the repository

**0.1** The earlier projects were made with "Use this template". Why is this one a clone with the template as
`upstream`?

<details><summary>Answer</summary>

Because this project is where the AIOps platform is measured and tuned, so its fixes will come one after the other.
With the upstream link a fix is made once, in the template, and arrives here with `git merge upstream/main`. With
"Use this template" every fix would have to be copied by hand, and the two would drift apart.

</details>

**0.2** Why are the platform's docs (`docs/aiops/`, the guides) kept here, when the earlier projects removed them and
linked the template instead?

<details><summary>Answer</summary>

Because of the upstream merges: a file deleted here and changed in the template conflicts at every merge. Kept as
they come, they merge silently, and they always describe exactly the platform this project runs on. The project's
own story goes into new files, `docs/project-notes.md` and `docs/project-questions.md`.

</details>

**0.3** The holdout collection will not come from this project. Why?

<details><summary>Answer</summary>

The analyzer is tuned on this project's incidents. A holdout from the same application would share its services, its
logs and its failure modes, so a good score there could mean the analyzer learned Dishpatch, not incidents. A
holdout from another application (another project on the platform, or a public benchmark) tests what the platform
promises: that it works for any app.

</details>

## Phase A: the application in `apps/dishpatch/`

**A.1** Timeledger's app went straight into `apps/`. Why does Dishpatch go into `apps/dishpatch/`?

<details><summary>Answer</summary>

Because `apps/` is not empty here: the AIOps layer's analyzer and example workload are in `apps/analyzer` and
`apps/demo`. The app's root files (`compose.yaml`, `global.json`, `scripts/`) would mix with them, and its
`build-images.sh` builds an image of every `apps/*/Dockerfile`: it would build the analyzer and the demo too. One
level deeper, the app keeps its own folder, and its scripts work unchanged, because each finds its folder from its own
path.

</details>

**A.2** The image tag is the last commit that changed `apps/dishpatch`, not the merge commit. What does that give?

<details><summary>Answer</summary>

A merge that only changes documents or the platform pushes nothing new: the job sees that the images of that commit
already exist and stops. And a tag always names the code that is in the image, so a deploy in phase D changes the
tag only when the app changed. With the merge commit's SHA, the same code would get a new tag at every merge.

</details>

**A.3** Phase 0 said the platform's files are not edited here. Phase A appended to four of them. Why is that
acceptable, and why not a separate script for the required checks?

<details><summary>Answer</summary>

Those four files are lists the project has to extend: the required checks, Dependabot's ecosystems, the ignore rules.
A block appended at the end, under its own heading, changes no line of the template, so an upstream merge conflicts
only if the template also appends there, and then keeping both is the answer. A separate script would not work for the
checks: `github-setup.sh` writes the whole ruleset each time it runs, so it would drop any check another script added.

</details>

**A.4** Why does Dependabot not update the .NET SDK and Playwright here?

<details><summary>Answer</summary>

Each lives in two files that must change in the same pull request. The SDK is pinned in `global.json` with
`rollForward: disable` and in the sdk image of the five Dockerfiles: a new image alone fails the build. Playwright is
the npm package of the browser tests and the browser image that runs them: a new package with the old image fails the
browser check. Dependabot opens one pull request per ecosystem, so these two are updated by hand.

</details>

**A.5** Why were the incident catalog, the dataset and the runbooks not copied with the app?

<details><summary>Answer</summary>

The incident catalog (`docs/incidents`, with `truth.json`) and the dataset hold the known causes: what the analyzer is
scored against, and what it must never see. They stay in the app's repository until phase G decides where the truth of
the recordings lives. The runbooks may be read by the analyzer; they come in phase D with the app's alerts. The checks
that read these files come with them.

</details>
