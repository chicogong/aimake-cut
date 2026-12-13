# @aimake/cut

**Storyboard-as-Code product demo video CLI for macOS** — Apple & Screen Studio-grade camera zooms, animated macOS cursor clicks with ripples, spotlights, hand-drawn circles, callout pills, auto-synced micro-SFX, and cinema scrim subtitles. **Zero Chromium. Native CoreGraphics (`1080p` / `2K` / `4K`).**

> **CLI binary name**: `aimake-cut` (intentionally not `cut`, so it never collides with POSIX `/usr/bin/cut`).

## Why `@aimake/cut`?

- **10x faster than browser-based renderers**: Compiles a lightweight native Swift (`CoreGraphics` + `CoreText`) binary on macOS and pipes raw frames straight to `ffmpeg` (BT.709, `CRF 15`, `deblock=-1,-1:aq-mode=3` tuned for razor-sharp UI typography).
- **Native `--2k` (`2560x1440`) & `--4k` (`3840x2160`) vector/Retina scaling**: Rasterizes fonts, strokes, shadows, and 2x Retina screenshots natively at 2K/4K without changing any `1920x1080` layout coordinates.
- **Cinema Stage framing (no PPT slide bars)**: Ambient mesh-gradient backdrop, 88% full-stage floating macOS window, ephemeral top-left chapter tags, and borderless scrim subtitles.
- **Auto-synced procedural micro-SFX**: Automatically synthesizes mouse clicks (`~35ms`), camera zoom whooshes (`~260ms`), and callout pops (`~75ms`) directly from your `storyboard.json` timestamps.
- **Built for AI Coding Agents**: Ships with a bundled `skills/aimake-cut/SKILL.md` so Claude Code, Cursor, or Gemini can inspect your screenshots, pick exact coordinates, preview frames, and render launch videos autonomously.

## Requirements

- macOS (Apple Silicon or Intel)
- Node.js `>= 18`
- `ffmpeg` (`brew install ffmpeg`)
- `python3` (for procedural BGM + micro-SFX synthesis)
- Xcode Command Line Tools (`swiftc`)

## Quick Start

```bash
# 1. Scaffold a Cinema Stage starter project
npx @aimake/cut init ./my-demo

# 2. Pick exact normalized (0.0-1.0) coordinates on your screenshots
npx @aimake/cut picker

# 3. Verify a single keyframe in < 1 second before full render (supports --2k / --4k)
npx @aimake/cut preview ./my-demo/storyboard.json --at 4.5 --2k --out /tmp/check.png

# 4. Render crisp BT.709 MP4 with auto BGM + micro-SFX + cinema subtitles
npx @aimake/cut render ./my-demo/storyboard.json --2k --out ./my-demo/launch.mp4

# 5. Run technical QA gate
npx @aimake/cut qa ./my-demo/launch.mp4
```

Or install globally:

```bash
npm i -g @aimake/cut
aimake-cut --help
```

## Storyboard Motion Grammar (`storyboard.json`)

```json
{
  "product": "my-app",
  "brand_wordmark": "MY APP",
  "theme": "apple_light",
  "style": "cinema",
  "duration_sec": 24.0,
  "scenes": [
    {
      "start": 0.0, "end": 2.8, "kind": "kinetic_hook", "dark": true,
      "headline": "Ship faster without guessing",
      "headline2": "See the real UI before you merge"
    },
    {
      "start": 2.8, "end": 12.0, "kind": "screenshot_stage", "dark": false,
      "headline": "One-click visual review",
      "image": "./screenshot.png",
      "camera": [
        { "t": 0.0, "scale": 1.0,  "focus": [0.50, 0.50] },
        { "t": 1.4, "scale": 1.55, "focus": [0.78, 0.82] }
      ],
      "cursor": [
        { "t": 0.8, "pos": [0.40, 0.50] },
        { "t": 1.8, "pos": [0.85, 0.84], "click": true }
      ],
      "annotations": [
        { "type": "spotlight", "start": 1.2, "end": 4.2, "rect": [0.58, 0.78, 0.38, 0.10] },
        { "type": "circle",    "start": 1.7, "end": 4.2, "rect": [0.82, 0.80, 0.08, 0.06] },
        { "type": "callout",   "start": 1.9, "end": 4.2, "anchor": [0.85, 0.80], "side": "top", "text": "Copy & deploy" }
      ]
    }
  ]
}
```

## Bundled Agent Skill

Run `npx @aimake/cut skill` to locate `skills/aimake-cut/SKILL.md` for Claude Code, Cursor, or Gemini.

## License

MIT
