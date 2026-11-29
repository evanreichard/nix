---
name: writing-readmes
description: Use only when creating a new README or when the user explicitly asks to reorganize an existing README. For routine edits, preserve the existing structure.
---

# Writing READMEs

A new reader should see the product, understand its purpose, and know how to run it. Use this order:

1. **Banner.** Lead with a compact banner using the project name, mark, and colors. Give it the project name as alt text. Keep it short enough that the gallery and quick start are easy to reach on a phone.
2. **Screenshots.** If the product has a mobile interface, lead with a compact row of mobile screenshots; link a desktop view if useful. Otherwise show a readable desktop screenshot. Pick views that demonstrate distinct tasks with realistic synthetic data. Link thumbnails to full-size images and describe what each shows in its alt text. For a CLI, show a real command and its output; for a library, show a minimal usage example instead of inventing a UI.
3. **Description.** Explain what the project does in plain language. Use as few sentences as needed, up to four.
4. **Quick start.** Go straight to the shortest supported path from a fresh checkout or published release to first use. Include only required prerequisites, configuration, copyable commands, and the URL, command output, or result that confirms success. Check the commands against the repo and run them when practical.

Put feature lists, alternative install methods, development environments, architecture, and operations **after** the quick start. Link longer references instead of reproducing them.

## Verify the visuals

Prefer a single repeatable capture command against a disposable demo instance. Keep credentials, personal data, and production services out of captures. Inspect the rendered README at phone and desktop widths; check that both inline images and full-size links load.

For light/dark artwork, use `<picture>` with a dark `prefers-color-scheme` source and a light `<img>` fallback. On Gitea, wrap the **whole picture** in the link and use a full Gitea media URL for the dark `srcset`: Gitea rewrites relative `img src` paths but leaves `srcset` unchanged. Verify both color schemes in the rendered forge page when available.
