# Suwayomi KOReader Plugin: Deep Project State

Date: 2026-04-08
Scope: Full synthesis of all files under .apm

## 1) Executive Snapshot

Project: suwayomi.koplugin
Target runtime: KOReader on Kindle PaperWhite 6 (KOReader v2026.03)
Planning model: APM Dynamic-MD memory system
Current state: Feature implementation is broadly complete through Phase 4, documentation is complete through 5.2, but release completion is blocked by unresolved on-device validation closure in Task 5.3.

Practical release status: Not release-ready yet.

Why: The codebase has undergone heavy compatibility hardening (58 logged validation iterations in Task 5.3), but final device confirmation for persistence behavior, UI fallback behavior, and CoverBrowser mosaic rendering is still pending.

## 2) Source Inputs Read

All files in .apm were read and included in this synthesis.

### APM root
- .apm/Implementation_Plan.md
- .apm/HANDOFF_Task_5_3_Persistence_Diagnostics.md
- .apm/metadata.json

### Guides
- .apm/guides/Context_Synthesis_Guide.md
- .apm/guides/Memory_Log_Guide.md
- .apm/guides/Memory_System_Guide.md
- .apm/guides/Project_Breakdown_Guide.md
- .apm/guides/Project_Breakdown_Review_Guide.md
- .apm/guides/Task_Assignment_Guide.md

### Memory root
- .apm/Memory/Memory_Root.md

### Task logs by phase
- .apm/Memory/Phase_01_Foundation_and_Connectivity/Task_1_1_Create_KOReader_Plugin_Scaffold_and_First_Run_Configuration.md
- .apm/Memory/Phase_01_Foundation_and_Connectivity/Task_1_2_Implement_HTTP_Client_and_TLS_Policy.md
- .apm/Memory/Phase_01_Foundation_and_Connectivity/Task_1_3_Define_Suwayomi_Endpoint_Mapping_and_Data_Models.md
- .apm/Memory/Phase_02_Source_Discovery_and_Browsing_UX/Task_2_1_Build_Source_Catalog_Screen_with_Global_Search_Entry.md
- .apm/Memory/Phase_02_Source_Discovery_and_Browsing_UX/Task_2_2_Build_Source_Detail_View_with_Popular_Latest_and_Source_Search_Filters.md
- .apm/Memory/Phase_02_Source_Discovery_and_Browsing_UX/Task_2_3_Implement_List_and_Mosaic_View_System_with_Top_Right_Toggle.md
- .apm/Memory/Phase_03_Global_Search_and_Result_Navigation/Task_3_1_Implement_Global_Search_Results_Grouped_by_Source_with_Partial_Failure_Tolerance.md
- .apm/Memory/Phase_03_Global_Search_and_Result_Navigation/Task_3_2_Implement_Result_Item_Navigation_into_Manga_Detail_Context.md
- .apm/Memory/Phase_04_Manga_Detail_and_Chapter_Reading_Pipeline/Task_4_1_Build_Manga_Detail_Screen_with_Cover_Metadata_and_Chapter_List.md
- .apm/Memory/Phase_04_Manga_Detail_and_Chapter_Reading_Pipeline/Task_4_2_Implement_Chapter_Asset_Download_and_Temporary_Extraction_Pipeline.md
- .apm/Memory/Phase_04_Manga_Detail_and_Chapter_Reading_Pipeline/Task_4_3_Integrate_KOReader_Opening_for_Downloaded_Chapter_Content.md
- .apm/Memory/Phase_05_Documentation_Validation_and_Release_Packaging/Task_5_1_Maintain_Project_README_with_Basics_and_Quickstart.md
- .apm/Memory/Phase_05_Documentation_Validation_and_Release_Packaging/Task_5_2_Build_Detailed_Docs_Set_for_Architecture_API_Mapping_and_User_Guide.md
- .apm/Memory/Phase_05_Documentation_Validation_and_Release_Packaging/Task_5_3_Execute_Baseline_Manual_Smoke_Validation_on_Target_Device.md
- .apm/Memory/Phase_05_Documentation_Validation_and_Release_Packaging/Task_5_4_Prepare_v1_Release_Packaging_and_Installation_Instructions.md (empty)

## 3) Program Intent and Product Scope

The plugin goal is to provide an end-to-end manga reading flow inside KOReader, backed by a self-hosted Suwayomi server:
1. Configure server URL on first launch.
2. Browse sources and manga lists.
3. Run search workflows.
4. Open manga detail and chapter list.
5. Download chapter page assets.
6. Hand content to KOReader reader pipeline.

Planned constraints and design priorities reflected in logs:
- Compatibility across KOReader runtime variances.
- Graceful fallback for API drift between Suwayomi versions.
- Defensive handling of missing fields and mixed payload formats.
- Device-safe operation on e-ink hardware.

## 4) Current Completion by Phase

## Phase 1: Foundation and Connectivity
Status: Complete

Delivered capabilities:
- Plugin scaffold and menu entry.
- First-run setup flow for server URL.
- Persistent settings abstraction for configuration.
- HTTP client with TLS policy behavior.
- Baseline endpoint mapping and normalized model adapters.

Notable technical baseline:
- GraphQL-first strategy with REST fallback where needed.
- Early identification that API behavior can differ across deployments.

## Phase 2: Source Discovery and Browsing UX
Status: Complete

Delivered capabilities:
- Source catalog screen.
- Source filtering and global search entry point.
- Source detail workflows (Popular, Latest, Search).
- List and mosaic view mode toggle.

Implementation notes:
- Initial mosaic implementation existed in Phase 2.
- Later validation work in Phase 5 added deeper CoverBrowser-backed behavior.

## Phase 3: Global Search and Result Navigation
Status: Complete

Delivered capabilities:
- Global search results grouped by source.
- Partial-failure-tolerant behavior (failed sources do not collapse entire flow).
- Unified result navigation into manga detail context.

Integration quality:
- Navigation contracts were standardized so result items from multiple entry points feed a common manga detail flow.

## Phase 4: Manga Detail and Chapter Reading Pipeline
Status: Complete

Delivered capabilities:
- Manga detail presentation with metadata and chapter list.
- Chapter asset fetch pipeline with temporary extraction storage.
- KOReader opening integration for downloaded chapter content.
- Cleanup model for temporary content lifecycle.

Data transport pattern:
- Metadata and page discovery via mapped API layer.
- Per-page byte retrieval via REST routes.

## Phase 5: Documentation, Validation, Release Packaging
Status: Partial (blocking phase)

Task status:
- 5.1 complete (README baseline/quickstart)
- 5.2 complete (architecture, user guide, milestone/docs expansion)
- 5.3 partial (manual smoke validation with many fixes, not fully closed)
- 5.4 not started (release packaging and installation instructions)

## 5) Deep Dive: Task 5.3 Validation Reality

Task 5.3 is the main source of truth for current project risk and readiness.

The log documents extensive iterative stabilization work driven by target-device behavior, including:
- Persistence backend fallback architecture and diagnostics.
- UI selection compatibility fallbacks.
- Network transport scheme corrections.
- JSON decoder compatibility matrix.
- GraphQL query fallback chains for schema drift.
- CoverBrowser integration hardening and metadata sanitization.
- Callback-based search flow changes for async runtime behavior.
- REST parameter alignment corrections.

Important observed pattern:
- Most major defects were not syntax defects but runtime compatibility mismatches across KOReader build variants and Suwayomi API variations.

### 5.3 Areas Addressed

Persistence and settings resilience:
- Backend resolution chain was expanded and guarded.
- Diagnostics were added so runtime can report backend type and probe behavior.
- URL validation and whitespace normalization were improved.

UI/runtime compatibility:
- Settings and selection flows were refactored away from assumptions about synchronous selection APIs.
- Menu-widget fallback behavior was introduced for broader runtime compatibility.

Network/TLS and endpoint behavior:
- Protocol-sensitive transport fallback fixed (http vs https path).
- TLS hint behavior relaxed for compatibility.
- Health check route updated.

Serialization robustness:
- Multi-library JSON codec support added to handle environment variability.

API drift mitigation:
- GraphQL fallback query levels added.
- REST fallbacks for browse/search payload shape differences and parameter names.

Cover/mosaic rendering:
- CoverBrowser integration modules added.
- Metadata sanitization became stricter to avoid type-driven runtime failures.

Async behavior correction:
- Search flow moved from synchronous expectation to callback-driven flow to align with device runtime.

## 6) Architecture and Runtime Characteristics (As Implemented)

Observed architecture direction from logs:
- UI orchestration in catalog and settings modules.
- Centralized network and API adapter layers.
- Chapter pipeline as explicit download-extract-open sequence.
- Dedicated compatibility helpers introduced during validation:
  - JSON codec abstraction
  - CoverBrowser bridge/results modules
  - UI capability checks/fallback dispatch

Operational model:
- Primary read path uses source/manga/chapter discovery then temporary page extraction.
- Plugin uses defensive adaptation rather than strict dependency on a single KOReader or Suwayomi shape.

## 7) State of Documentation and Process Hygiene

Strong areas:
- Memory system use is consistent and phase/task logs are detailed.
- Iterative traceability is very strong in Task 5.3.
- Handoff document exists for persistence diagnostics and device-side next actions.

Gaps:
- Task 5.4 document is empty, indicating release packaging workflow has not begun.
- Validation closure criteria are implicit but not yet fully satisfied with captured evidence.

## 8) Contradictions, Drift, and Clarifications

### A) Global search expectations vs practical implementation
- Early contracts noted unsupported global search behavior in some contexts.
- Project implemented all-sources search via available REST fan-out style route and grouped UI behavior.
- Outcome: Feature exists, but internal expectation naming and API semantics evolved.

### B) Mosaic maturity timing
- Phase 2 marked view-mode system complete.
- Phase 5 then introduced heavier CoverBrowser integration during validation.
- Outcome: Phase 2 delivered baseline mode structure; production-grade rendering compatibility arrived later.

### C) GraphQL-first intent vs REST stability
- Plan and early logs favor GraphQL-first abstraction.
- Validation period observed better stability for some browse/search flows via REST variants.
- Outcome: Practical hybrid strategy shifted toward whichever path is most stable per operation.

## 9) Risks and Remaining Blockers

Critical blockers before release:
1. Final on-device persistence confirmation remains pending.
2. End-to-end source browse/search behavior must be confirmed in the target runtime after callback and fallback changes.
3. CoverBrowser mosaic behavior needs final verification under real device rendering conditions.
4. Task 5.4 packaging cannot be reliably finalized until 5.3 closure evidence is complete.

Key risk statements:
- If runtime resolves to volatile settings backend, configuration persistence can fail across restart.
- If a KOReader build diverges further in UI APIs, fallback behavior may still need another adaptation pass.
- If Suwayomi schema/route drift continues, adapter fallback chain may require ongoing maintenance.

## 10) What Is Definitely Done vs What Is Not

Definitely done:
- Core plugin feature surface through chapter opening pipeline (Phases 1-4) is implemented.
- Documentation baseline and deep docs set are implemented (5.1, 5.2).
- Static diagnostics and compatibility hardening work in Task 5.3 is extensive and documented.

Not done yet:
- Device-side sign-off proving persistence, browse/search UX, and mosaic rendering are stable under target runtime.
- Release packaging and final installation instructions (Task 5.4).
- Final release-readiness declaration based on complete smoke evidence.

## 11) Immediate Next Actions (Priority)

1. Execute handoff checklist in .apm/HANDOFF_Task_5_3_Persistence_Diagnostics.md on target device and capture outputs.
2. Close Task 5.3 with explicit pass/fail evidence for:
   - Persistence diagnostics and restart behavior
   - Source browse/search flows
   - CoverBrowser mosaic rendering
3. Create and complete Task 5.4 content:
   - Packaging structure
   - Install/update instructions
   - Known limitations and compatibility matrix
4. Produce release candidate state snapshot once 5.3 and 5.4 are closed.

## 12) Bottom Line

The project is in late-stage stabilization, not early development.
Most engineering work is already done, and the main uncertainty is runtime confirmation on the actual device environment. Once Task 5.3 is formally closed with captured diagnostics and Task 5.4 is authored, the project should be able to transition into a v1 packaging/release path with a clear risk profile.
