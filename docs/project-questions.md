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
