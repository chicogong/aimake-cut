---
name: aimake-cut
description: Direct, animate, preview-verify, and render Storyboard-as-Code product demo videos on macOS using @aimake/cut (aimake-cut CLI: Cinema Stage framing, 1080p/2K/4K CoreGraphics rendering, camera zooms, cursor clicks, spotlights, hand-drawn circles, callouts, auto micro-SFX, and QA gates).
---

# @aimake/cut Director Skill

Use this skill whenever the user wants to turn product screenshots into a polished, non-PPT product launch video using `@aimake/cut` (`aimake-cut`).

## Core Rules (Anti-AI-Slop & Visual Precision)

1. **Always use `"style": "cinema"`**: Avoid permanent top PPT bars, slide counters (`02 / 06`), and bulky bottom subtitle pills. Use ambient mesh gradients, 88% full-stage floating windows, ephemeral top-left chapter tags, and borderless scrim subtitles.
2. **No 3-card pain-point PPT openings**: Start with a 2–3s `kinetic_hook` (1–2 concrete human sentences) or jump straight into real UI at `0.0s`.
3. **Human copy only**: Never write buzzword slogans. Describe one concrete workflow from click to outcome.
4. **Retina screenshots first**: Capture source screenshots at `2x` DPR (`>= 2400px` wide) so `1.5x` camera zooms stay razor-sharp; use `--2k` or `--4k` when exporting for YouTube/Bilibili or HiDPI embeds.
5. **Never guess coordinates blindly**: Inspect every screenshot visually or launch `npx @aimake/cut picker` to record exact normalized `0.0–1.0` coordinates.
6. **Mandatory Preview-Inspect-Fix loop**: Before a full render, run `npx @aimake/cut preview <storyboard.json> --at <sec> --out /tmp/check.png` on key action frames and visually inspect the PNGs to catch clipping, misaligned cursors, or missing callouts (`anchor` + `side`).

## Standard Workflow

1. Inspect the user's screenshots and plan 2–4 concrete beats aligned to narration or subtitles.
2. Write `storyboard.json` (`"style": "cinema"`) with `camera`, `cursor`, and `annotations` (`spotlight`, `circle`, `box`, `arrow`, `callout` using `"anchor"` + `"side"`).
3. Run `npx @aimake/cut preview storyboard.json --at <t> --out /tmp/preview.png` and inspect the PNG.
4. Run `npx @aimake/cut render storyboard.json --2k --out launch.mp4` (auto-synthesizes BGM + synced click/whoosh/pop micro-SFX).
5. Run `npx @aimake/cut qa launch.mp4` and confirm `A/V drift <= 0.05s` and BT.709 output.
