# Tempo originality and rights roadmap

## Current state

Tempo has its own product name and branding. The UI refresh adds a newly arranged navigation sidebar, clearer setup steps, simpler wording and an in-app credits panel.

The desktop source is **not yet a clean-room rewrite**. The source package identifies the application as derived from Lore v1.1.0. Several substantial parts of the app still derive from that source, including the macro engine, macro model/serialization, settings handling, platform integration, and parts of the GUI and widgets.

## Safe handling now

- Keep the bundled `LICENSE`, this file, `THIRD-PARTY-NOTICES.md`, and the original attribution notices.
- Keep the upstream no-sale notice in mind; do not sell the derivative or package it in a paid bundle without written permission.
- Do not remove third-party copyright lines or replace them with a blanket "Copyright ZyroRBX" claim.
- Do not imply that a UI redesign makes the underlying source copyright-free.
- Keep this repository private while the license position and source reuse are being reviewed.

## What a clean-room path would require

To remove reliance on Lore, Tempo would need a genuinely independent implementation based on feature requirements and public behavior, not by editing, translating or cosmetically changing copied source. The rewrite would need to cover all derived expressive code and assets, then pass functional tests for macro playback, recording/editing, Rivals settings parsing, import/export, Discovery, activation and Windows integration.

A separate code-origin audit and dependency-license inventory are required before claiming that the product is independently implemented. If the current MIT license and no-sale notice are unclear or incompatible, ask the upstream author for written clarification or permission and obtain qualified legal review.

## Do not claim

Do not describe the current project as "copyright-free", "100% original", "clean-room", or free of third-party rights. The accurate description is: **Tempo is a modified derivative with Tempo-specific branding and UI contributions; required upstream notices are retained.**
