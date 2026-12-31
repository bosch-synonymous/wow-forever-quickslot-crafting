# World of Warcraft addon production guidance

Distilled from the Menubar and For the Hoard production and compatibility work, 2026-11-21 to 2026-11-23. Use the relevant sections for substantial WoW addon work. Apply this guidance proportionately: explicit user requirements and applicable repository instructions govern the task. Preserve existing work and explain consequential tradeoffs. A small provider does not need the architecture of a large addon framework.

The principles are reusable across addon projects. Specific API names are examples whose availability and behavior must be verified for the intended client. Menubar's themes, click conventions, module boundaries, save layout, interface number and polling intervals are product decisions, not universal requirements.

## Establish the problem and learn before implementing

- Start with what the intended client already does and identify the gaps worth filling. Describe manual actions and automatic behavior separately; an organizer button does not establish control over future loot routing.
- Describe the observed behavior, expected behavior and actual failing call path. Separate client observations, documented contracts, assumptions and mock results. A passing test cannot validate an invented native return shape.
- Prefer one small read-only diagnostic that distinguishes plausible causes over repeated guesses. Include addon version, relevant public API results and context; avoid unrelated output and restricted data. Keep expensive traces opt-in and bounded, with an explicit stop. Once disabled or full, stop collecting geometry/stack data. Keep probes separate from painting/repair paths, guard reentrancy and identify callbacks caused by diagnostic reads.
- Consult Blizzard's generated API declarations and shipped UI for the relevant product/branch, then maintainer documentation, issues and release explanations from comparable addons. Learn why a design exists and which failures it addresses. Reuse existing evidence for routine changes; refresh it when the client contract or uncertainty changes.
- Compare realistic alternatives and choose a bounded correction. Record the problem, evidence, independent implementation decision, tradeoff, regression coverage and remaining native checks in durable documentation. Leave well-supported working code intact when no improvement is justified.

## Keep implementation and asset provenance explicit

Our default is an original implementation. Learn concepts and requirements from other addons without copying, translating or adapting their implementation or assets. Start with documentation, issues and release notes. If source inspection is necessary, record what was inspected and extract the contract or requirement before implementing independently. Disclose source exposure; do not call it clean-room work.

Distinguish original code/artwork, client-provided facilities referenced at runtime, factual client records and third-party material. Record sources, relevant permissions and generation steps. An available open-source license alone does not authorize departing from a project's independent-implementation requirement. Evaluate libraries or asset reuse only when consistent with explicit project requirements and the relevant permissions; do not import a framework merely because comparable addons use it.

## Separate compatibility questions

| Question | Evidence and response |
| --- | --- |
| Will the loader consider this addon current? | Maintain the relevant TOC interface declarations and dependency/load metadata. A TOC update does not repair a changed API. |
| Which WoW product is supported? | Declare the intended edition/flavour. Broad family labels do not establish identical behavior across products. |
| Can this feature work now? | Verify callable APIs, public return shapes, fields, ranges and semantics at the point of use. Presence alone is insufficient. |
| Where did static facts come from? | Record source tables/builds, hashes, joins, generator version and scope. These establish provenance, not automatic runtime eligibility. |

Prefer verified capability and data contracts to blanket build/version gates. Use a product- or version-specific branch when an evidenced semantic difference requires it, and document that difference. Do not expire otherwise valid behavior solely because an executable build label changed. Conversely, matching labels do not prove an API still works. Changing TOC/loading policy and refreshing factual datasets are separate maintenance tasks. [WeakAuras guidance](https://github.com/WeakAuras/WeakAuras2/blob/main/AGENTS.md#supported-game-versions), [Ace3 release history](https://www.wowace.com/projects/ace3/files/8908276), and [DBM's Forever flavour correction](https://github.com/DeadlyBossMods/DBM-BurningCrusade/releases/tag/r20) illustrate these distinctions.

## Read data safely and represent uncertainty honestly

- Validate the container before its fields, and each public value before comparison, indexing, formatting, concatenation or arithmetic. Preserve the difference between `nil`, `false`, an empty result and a valid zero. Lua truthiness is not a type or state check.
- Use the intended client's supported restriction checks before operating on secret/restricted data. A protected call catches exceptions; it does not make its returned data public or authorize otherwise blocked operations.
- Check finite numeric inputs, integer/domain bounds where required, and derived arithmetic. Finite operands can still produce overflowing differences or geometry. Choose formatting that supports the documented amount range rather than assuming a platform-sized integer formatter is sufficient.
- Keep missing, loading, unavailable, restricted, invalid and complete states distinct when the user or recovery path needs the distinction. Use readable unknown/neutral presentation; do not invent a zero, faction, progress value, ownership classification or measurement unit.
- An alternate API may cover an absent/unsupported contract when its semantics are verified. Do not use another API, a cache or static facts to reconstruct an explicitly restricted result. Respect the intended client's combat/protected-action rules; do not design an adapter to evade them.
- Protect expected transient reads locally so the feature can recover at its next suitable event/poll. Unexpected implementation or native-rendering failures should remain diagnosable rather than being swallowed as unavailable data.

Existing API names can retain their spelling while changing return semantics. [Ace3's documented messaging return-contract change](https://www.wowace.com/projects/ace3/files/5320040) is a concrete reason to check results as well as function availability.

## Observe without changing the user's game state

Reading data should not silently change the watched faction, map selection, collapsed lists or preferences. Keep an addon's chosen focus separate from Blizzard's focus unless synchronization is an explicit feature. Prefer APIs that expose the needed data directly; if an unavailable API would require mutating shared UI to discover information, document the limitation and evaluate the tradeoff first.

Offer meaningful exposed/possessed choices when practical; retain stable IDs internally without making users discover numeric IDs. Preserve a saved choice that temporarily disappears. Mark experimental units or semantics honestly, and distinguish game-level measurements/controls from operating-system-wide ones.

Before an action from an already-open menu or slider writes a setting, recheck the relevant current readable state. Suppress writes during control initialization/synchronization. Bound and validate user input, verify acceptance through the API's documented result/readback where available, and report an unavailable or rejected write without claiming success.

## Protect saved state and existing contracts

- Declare SavedVariables and TOC dependencies/load order deliberately. Initialize persistence and game-dependent features at the lifecycle stages their data requires; do not assume file execution means every character API is ready.
- Keep persisted data separate from frames, callbacks, timers and transient caches. Deep-copy mutable defaults per independent instance and merge newly introduced fields without replacing explicit saved choices.
- Check the saved root and schema before mutation. Preserve unknown future schemas and unrecognized representations, report the issue and avoid replacing them with empty defaults. Migrate only understood versions through explicit, repeatable steps.
- Keep resets within their named scope. End matching active drags, previews or delayed writes before clearing their saved values, so a stale callback cannot put them back. Resetting a palette must not also reset positions or another palette.
- Changing factory defaults need not migrate existing configurations. Distinguish newly introduced missing fields from older omitted fields with historical implicit behavior. Preserve the latter deliberately; an explicit reset can apply current defaults.
- Retain unknown fields, absent-provider instances and temporarily unlisted selections where compatible with the supported schema. Normalize understood malformed fields deliberately. An editor-only fallback should not rewrite saved values merely because the page opened.
- Reserve existing identifiers before repairing duplicates/missing IDs. Choose collision/exhaustion handling appropriate to the identity scheme; generated numeric IDs need finite bounds and relevant boundary/wrap tests. Choose character identity and account/character/profile scope according to product needs; do not impose Menubar's counter pattern, name/realm keys or shared-appearance split on another addon.
- Treat supported-but-undocumented behavior as a compatibility surface during refactoring. Validate declarations before registering partial state, including callbacks, dense lists, duplicate keys, supported setting types and effective numeric bounds after defaults. Integer ranges must contain an integer.

## Extension boundaries and character identity

Validate plugin declarations before registration commits, including persistence-safe defaults. Retain an owned declaration snapshot so later caller edits cannot disagree with cached event/scheduler metadata. Do not turn ordinary extension mistakes into partially registered features.

Callbacks can request another refresh or structural change while a host is iterating its components. Coalesce or defer that work to a bounded phase; do not recursively rebuild the same objects. Delayed native callbacks are separate invocation boundaries: explicitly bind their owner/session and contain errors rather than assuming an enclosing declaration's protection still applies. Deduplicate failures by the operation that failed; success in an unrelated update does not end that failure episode.

Native frames persist for the UI session. Distinguish construction/destruction from repeated activation/deactivation, and opt into retained or pooled reuse only with a compatible cleanup contract. Cleanup must release timers, subscriptions and borrowed UI; a callback guard does not cancel those resources. Do not promise arbitrary third-party objects are reusable without their cooperation.

Character identity is a product/API contract, not a display-label convention. First name, surname, realm and ruleset labels can have different meanings across products or updates. Prefer a public stable player identifier where supported; validate availability before creating saved state. A migration must reproduce the actual prior key rule, preserve originals and unknown fields, remain repeatable, and offer a supported explicit choice when old records are ambiguous.

## Give every callback and native resource a clear owner

Keep the responsibilities for persistence, data reads, layout, mouse scripts and native resources explicit. Use small stable interfaces where components need them; add abstractions or optional callbacks for demonstrated needs. Avoid making a host understand each provider's artwork.

Retain an allocated frame/texture/region immediately, before subsequent configuration can fail. Track allocated and ready states separately; resume incomplete setup using owned objects. Where native template creation itself fails before returning an object, handle that supported failure path without repeatedly allocating or pretending ownership of an inaccessible object. Distinguish a genuinely unsupported template from a transient missing result before negative-caching it.

For hooks or registrations that cannot be removed, verify the intended client's actual success/failure contract. An exception or ambiguous result may occur after attachment. Distinguish a definite refusal from an unknown outcome; blindly retrying can install duplicate permanent callbacks. If safe restoration depends on an observer, confirm it is attached before borrowing the native UI; defer the optional feature on refusal.

Cleanup must tolerate partial creation and repeated calls. Hide owned content, clear external registrations/tickers/session callbacks, invalidate presentation caches as needed, and permit a documented retry. Error presentation should restore readable text, anchoring and width after custom graphics or gauges. Do not assume destroying/recreating a context is the only recovery strategy.

Isolate extension callbacks so one instance cannot stop unrelated features. Preserve the original diagnostic even if reset, presentation, logging or error-label code fails. Deduplicate repeated identical reports while retaining a useful visible diagnostic and an explicit recovery path. A later successful call to the failing operation should allow a new failure episode to be reported.

## Respect native UI lifetimes and shared controls

- Use native settings, menus, tooltips and pickers where they fit the intended experience. Verify their actual contract; native styling is not evidence that lifetime or resource ownership is automatic.
- When reusing pooled controls, clear previous callbacks, ownership tokens, focus and transient state. Scope asynchronous/native callbacks to the current owner/session and ignore stale callbacks after a page/window is dismissed.
- Color previews and confirmed settings have different lifetimes. Cancel restores the values at the current opening, including after a previous accepted session. Verify callback order and invalidate ownership on native dismissal. Never hide a shared picker now claimed by another addon.
- For a menu compositor that requires managed attachments/tickers, use those APIs inside its managed elements. Ordinary frames elsewhere still use their normal creation APIs. Do not generalize one compositor's rules to every WoW frame.
- Apply appearance to owned content without mutating shared Blizzard font objects or other addons' UI. Use actual available font faces for weight/slant where required, and deliberate contrast treatment for progress overlays. Verify texture/atlas success when observable; a non-throwing nil return is not necessarily proof of application.
- A getter may canonicalize an accepted asset identifier. Compare semantic identity using verified client behavior rather than requiring the original spelling; atlas-name casing is one example. Preserve rejection of genuinely different, missing, malformed or restricted readback. Test canonicalized getter results as well as setter arguments; a mock that merely echoes the input can hide this defect.
- Match alpha parenting to the promised setting: a background-opacity control should fade the surface while framing/content retain their intended alpha. Parent alpha affects children; verify zero and fractional opacity as well as opaque appearance.

[AceGUI's public widget documentation](https://www.wowace.com/projects/ace3/pages/ace-gui-3-0-widgets) provides useful lifetime and visibility concepts. [Blizzard's Forever ColorPicker](https://github.com/Gethe/wow-ui-source/blob/forever/Interface/AddOns/Blizzard_ColorPickerFrame/Mainline/ColorPickerFrame.lua) was inspected for session ownership and callback order. These sources inform independent decisions; verify the equivalent native contract for a new target.

## Extend native windows without fighting their layout

- Preserve native panel registration, close/Escape behavior, input handlers, search and tooltips. Choose hook points around the actual native lifecycle. A post-hook cannot prevent an unwanted native click action; any necessary interception must run before that action, preserve ordinary input and respect protected-action rules.
- Bind content-specific state to the current logical identity, not a pooled frame name or enumeration order. Recheck identity before delayed work or cleanup; a displayed bank page need not correspond to one physical bag. Keep native-object restoration baselines until safely restored, even when that object's content changes.
- Compare geometry in a common coordinate space using the actual parent/effective scales. Include visible sibling controls and borders when reserving space; a font string's padded box may differ from its drawn text. Solve from an understood baseline and bound settling work so repeated refreshes do not accumulate growth or alternate between layouts.
- Track the native baseline and our last accepted write for each changed property. Before reapplying or restoring, check that the property is still ours. Preserve an unexpected resize or anchor change and reconcile through a verified native reset or an explicit integration with the other addon. Coupled writes need partial-failure recovery that restores only the properties still owned.
- Separate content-renderer sizing from the owning container's layout policy. A renderer's dimensions need not be a new reserved-row baseline. Exercise native updates while replacement content is hidden, and classify notifications by the property that changed; a width-only notification does not by itself establish a new reserved height.
- Before detaching chained windows, snapshot their resolved positions. Account for every window a global layout helper can affect and restore dependencies first. When implementing automatic placement, preserve remembered choices and test opening order, unequal sizes/scales, overflow and resets. Keep fallback placement separate from user preferences.
- Verify whole-window compositing and click-to-front behavior when windows overlap, including backgrounds and later-created decorations. Prefer supported native grouping/raising over manually rewriting every descendant's frame level or strata.

The inspected Forever [container layout](https://github.com/Gethe/wow-ui-source/blob/forever/Interface/AddOns/Blizzard_UIPanels_Game/Mainline/ContainerFrame.lua) and [bank layout](https://github.com/Gethe/wow-ui-source/blob/forever/Interface/AddOns/Blizzard_UIPanels_Game/Camelot/BankFrame.lua) illustrate pooling, native placement and physical storage identities. These mutable source mirrors informed the For the Hoard review; verify the relevant client contract for new work.

## Make settings and visual changes clear

Keep labels readable at the supported panel sizes and native font scale. Use available space before adding scrolling to a small settings page. Enable controls when they can affect the current mode, while retaining their inactive values. Give visually different elements separate controls when one setting cannot express the user's intent; avoid redundant buttons and explanatory text for ordinary interaction.

Check decoration in the actual client with occupied and empty slots, search dimming, hover/quality indicators, different UI scales and zero/fractional opacity. Correct RGB and alpha values do not prove an outline is visible: native art, draw layer, frame level and physical stroke width all matter. Adjust owned decoration without tinting or reordering unrelated native art.

## Schedule and cache according to actual change

- Prefer verified events for discrete changes and modest polling where needed. An event being accepted does not prove its semantics or completeness. Handle optional unsupported events locally; retain a justified fallback.
- Cache immutable metadata and presentation measurements, such as font/text widths, with explicit invalidation. Keep inventory counts, live player state and live measurements such as latency fresh. Do not persist restricted/live data to create an alternate access path.
- Async item/data requests need bounded retries and completion handling. Avoid request floods, but do not leave a transient failure permanently stuck behind a requested flag. Distinguish a confirmed negative result from unresolved data.
- Bound texture pools, timers and retry work. Avoid repeated allocations, native setters, resizes and layout work when the result is unchanged. Allocate optional settings and decoration on first use where practical, then reuse them. Update selection state in an existing native menu when supported instead of regenerating it on every refresh. Measure before adding a broad cache or scheduler framework.
- Use frequent updates only where the visible feature needs them. For visual-only work, account for ancestor visibility (`IsShown` and `IsVisible` answer different questions) and define behavior on resume. Do not pause hidden background work that the feature actually requires.
- Separate scheduling phase/carry from elapsed time passed to an animation. Count actual time once, and define how manual/event updates and suspension reset pending elapsed time.
- Reserve stable widths for changing labels when neighboring controls should stay still. Measure the actual font, format, prefixes, representative/full value range and unavailable placeholder; invalidate measurements when those inputs change.

## Measure performance claims

A client-reported addon-memory snapshot does not establish a leak, whole-process RAM use or an allocating call path. Compare a fixed workload, recording installed version, inventory, settings, UI scale, enabled addons and profiling overhead. Refresh the client's measurement; separate first-use cost, temporary allocation and growth across repeated batches.

Offline resource/allocation counts do not establish native RAM or CPU savings. Check resource counts stabilize after warmup and measure the client separately. Avoid forcing production garbage collection to improve a displayed number or calling an addon lightweight solely because its source is small.

## Keep static-data fallbacks bounded and reproducible

Prefer authoritative live results. When static client records are needed, keep the smallest useful dataset, deterministic generation, source hashes, joins and inclusion/exclusion criteria. Validate current identities/context before using it, including instance and live-state distinctions where relevant. Do not fabricate unknown records to make the display look complete.

Label baseline/static results as such and explain material limitations in the UI/documentation. Stable identifiers and localized names cannot detect every semantic change. Refresh data when authoritative records or observations show it changed; a build label alone proves neither change nor continued correctness. Ensure a fallback cannot override a known live classification or restricted result.

## Test the actual contract and deployed artifact

Use syntax/runtime checks matching the intended client's Lua dialect. The [Lua language reference](https://www.lua.org/manual/5.1/manual.html) documents its own runtime; stock Lua or a test harness does not reproduce WoW's embedded extensions, restrictions or UI.

Choose tests that protect changed behavior and meaningful failure paths. Inject missing/throwing APIs, actual observed return shapes, restricted sentinels, valid zeroes, malformed/overflowing values, stale menu callbacks, partial creation and repeated recovery. Test integration through the real host/component interface where isolation would hide the issue. Preserve compatible behavior as well as testing new validation.

Repeated redraw/rebuild/recovery checks should verify resource bounds and identity reuse. Exercise text width, font/format changes, scaling/layout extremes and relevant saved-data migrations. A test runner must identify the intended sources through actual package structure/TOCs, reject ambiguous copies and make required skipped integrations visible. Directory names are not proof of which checkout was tested.

Keep a proportionate native-client checklist for rendering, scale/input, event timing, combat/taint/restrictions, shared frame pools, actual writes and persistence across reload/login. For click toggles, check native menu dismissal and mouse-down/button-up ordering. Report automated and native results separately. Record user feedback at its stated scope and identify the tested version/artifact; general approval does not establish unreported edge-case results. A restricted sentinel tests our guard ordering; it does not reproduce the client's restriction machinery. Documentation-only changes need link/content checks rather than an unrelated runtime test run.

## Package and release deliberately

- Validate all inputs before producing a package: expected addon folders, TOCs, dependencies/load order, metadata and referenced files. Canonicalize case before deduplicating addon names. Reject paths that leave the intended addon tree.
- Include every runtime asset, including files referenced from Lua rather than listed in a TOC. Exclude test tooling, secrets, research and development dependencies. Keep exact folder/TOC/asset casing and the correct addon-directory layout at ZIP root.
- Build into a fresh output directory outside source/game files. Verify source, copied tree, manifest membership/hashes and actual archive entries/bytes agree. Keep runtime/TOC versions and release tags consistent. Rebuild after any shipped change, including defaults, documentation or assets; identify the exact final ZIP. Artifact integrity does not prove native functionality.
- Document clean installation/update steps, SavedVariables compatibility and any restart needed after new addon folders or TOC/load-order changes. Avoid stale loose files or obsolete TOCs when replacing an installed addon. Distinguish the running version, on-disk TOC/Lua, packaged ZIP and inspected checkout when diagnosing behavior; newer source or replaced files do not establish which code is already loaded.
- Review Git publication and addon packaging separately. An ignored file can already be tracked, and packaging exclusions do not keep it out of Git. Inspect the staged/tracked paths and patch for credentials, account data, local paths, captures and generated artifacts. Preserve required source assets and deliberate portable configuration. Verify the remote contains the intended runtime source and assets; a working Source link or README/license-only repository does not establish source publication.
- Keep durable design, provenance and operating instructions in versioned documentation. Keep raw downloads, experiments, detailed review reports, logs, screenshots and build receipts in the repository's ignored working-artifact area. Guidance needed by a fresh clone must not depend on an ignored local report.
- Installation, publishing and other external writes follow the user's authorized scope and applicable environment rules. This guide adds no approval workflow.

## Write for players and prepare the project page

Preserve the author's supplied wording unless editing it is requested. Keep the project page and player README consistent about features, supported clients, settings access, installation/update steps, compatibility and issue reporting. Write changelogs around changes players need to know; keep the debugging diary and internal control wiring in development notes.

Check the public author credit, license and packaged license text, addon-menu/project icons, source/support links, dependency declarations and game-version labels. Distinguish a prepared ZIP, uploaded file, approved release and publicly available download. A private preview or successful build does not establish what users can install.

Use real client captures for the gallery, with consistent framing and scale for comparisons. Remove distracting overlays at capture time where practical. Preserve originals and constrain requested cleanup to the authorized area; disclose material editing. Do not invent game UI or imply an untested behavior.

## Choose the simplest supported release automation

Confirm the intended publishing route before adding automation. CurseForge's native packager builds repository source; it does not fetch an attached GitHub Release ZIP. A Source link alone does not enable packaging. Use its tagged-commit setting when releases should follow version tags. A GitHub Release page and a pushed tag are distinct events. Use a custom workflow when required checks or a different release trigger justify one. Verify the current [CurseForge packaging](https://support.curseforge.com/support/solutions/articles/9000197281-automatic-packaging) and [GitHub event](https://docs.github.com/en/webhooks/webhook-events-and-payloads#push) contracts when configuring this.

With GitHub's push webhook and CurseForge's tagged-commit mode, notification and packaging are separate:

| Action | Push notification | Packaging triggered |
| --- | --- | --- |
| Commit locally | No | No |
| Push ordinary branch commits | Yes | No |
| Push a new version tag | Yes | Yes |

Keep repository layout separate from installed addon layout. Review PackageMeta naming, ignored paths, folder moves, changelog and license handling against the [packager's documented rules](https://support.curseforge.com/support/solutions/articles/9000197952-preparing-the-packagemeta-file). If both `.pkgmeta` and `pkgmeta.yaml` exist, the latter takes precedence; ignores run before folder moves. Check the first remotely generated ZIP and its metadata, then recheck after packaging changes. A local layout simulation is not proof of server output. Keep webhook/upload tokens out of source, documentation and logs.

Verify that the remote tag identifies the tested commit and that the packager can read the repository. Diagnose webhook delivery, packaging, generated files and approval/download availability separately. A successful webhook response does not establish a published addon. GitHub does not automatically redeliver failed webhooks; inspect the [delivery outcome](https://docs.github.com/en/webhooks/using-webhooks/handling-failed-webhook-deliveries) and existing CurseForge files before replaying an uncertain request.

If a custom publishing workflow is justified, validate its YAML and event conditions with appropriate tooling. Preserve the verified ZIP and receipt before uploading. After an ambiguous upload result, inspect remote state before retrying; workflow concurrency does not make publication idempotent.

## Use this guide in another project

Keep the repository's `guidance/wow-addon-production.md` and its reusable installed copy at `~/.codex/guidance/wow-addon-production.md` synchronized. Review local differences before updating the template or existing standalone copies. A new project's AGENTS.md can say:

```markdown
For substantial World of Warcraft addon work, read
`~/.codex/guidance/wow-addon-production.md` and apply the relevant sections.
Use it proportionately; follow explicit user requirements and repository instructions.
```

For a repository that must work without the shared user file or companion checkout, include a versioned project copy and link it with a relative path. Keep project-specific decisions in that project's instructions/design notes. Extend this guide when a new verified lesson is broadly useful; retain the evidence and avoid turning one addon's solution into a universal requirement.
