# Project instructions

## WoW addon production
Development should be ethical and not flagrantly re-use code from projects by other authors online. Referencing other projects code to analyse and understand and learn from it is acceptable.

For substantial World of Warcraft addon work, read [guidance/wow-addon-production.md](guidance/wow-addon-production.md) and apply the relevant sections. 

Use it proportionately. Follow explicit user requirements and applicable repository instructions, preserve existing work, and explain consequential tradeoffs. Keep project-specific decisions in this repository. If neither copy is available in a standalone clone, retain the inline requirements below and note the missing reference.

## Development artifacts
Store generated evidence, validation receipts, test results, logs, detailed review reports and one-off working files under the repository-root scratch/ directory. It is Git-ignored. Keep doc/ for durable design, methodology and operating documentation. Shared guidance must not depend on local run artifacts being present in a fresh clone. Add generated evidence to Git only when explicitly requested.

## Evidence and independent implementation
Before substantial API, compatibility or design work, consult Blizzard's contracts and relevant maintainer documentation, issues or release notes from comparable addons. Record applicable lessons, their reasons and limits, alternatives, the chosen approach, sources and validation in doc/. Reuse existing evidence for routine edits; keep raw research in scratch/.

Keep our implementation and artwork original. Learn concepts and requirements; do not copy, translate or adapt another addon's implementation or assets. Prefer documentation and maintainer explanations before source inspection, and record any source inspection accurately.

Separate TOC loading metadata, product flavour, runtime capabilities and data provenance. Prefer verified API/return/data contracts over blanket version gates; justify any version-specific branch with an evidenced semantic difference.

Confirm the actual failure path, distinguish client observations from mock results, and protect restricted values. Prefer one useful diagnostic over repeated guesses. Shared rationale and examples are in the core repository's guidance/wow-addon-production.md; these rules also apply when working in a standalone widget clone.

## GitHub repository setup

Use [tools/Initialize-GitHubRepository.ps1](tools/Initialize-GitHubRepository.ps1) with PowerShell 7 to create or link the current project's `wow-forever-<folder-name>` GitHub repository using the current Git Credential Manager sign-in. Private is the default; `-WhatIf` provides an offline preview. The workspace tasks **GitHub: Create repository** and **GitHub: Preview repository setup** run the helper. Setup does not stage files, create commits or push; use normal Git after setup.
