# LinkedIn article asset instructions

When preparing an article from `article/` for LinkedIn:

## Identify unsupported content

- Find every Markdown table, diagram, chart, and fenced code block.
- Do not add image links or other markup to the source article. The article text must remain publishable as plain text.
- Create one readable PNG screenshot for each substantial table, diagram, chart, or code example that would lose meaning when pasted as text.
- Skip decorative or duplicate snippets when a single screenshot can represent the same concept without reducing clarity.

## Render consistently

- Store generated assets in `article/images/`.
- Use a light theme: white or near-white background, dark text, restrained blue accents, and accessible contrast.
- Use descriptive kebab-case names that match the article's figure intent, for example `local-byok-three-surfaces.png`.
- Prefer a 16:9 or 4:3 canvas with enough padding for LinkedIn's preview and mobile scaling.
- Tables must have a clear title, visible column headings, comfortable row height, and no clipped text.
- Diagrams and charts must include labels, a small legend when needed, and directional relationships that remain understandable without the surrounding article.
- Code screenshots must use a monospace font, syntax highlighting, line numbers when useful, and a short title identifying the language or purpose.
- Keep each screenshot self-contained; do not rely on hover states, animation, or UI controls.

## Protect sensitive data

- Never capture API keys, tokens, passwords, tenant IDs, subscription IDs, private repository names, customer data, personal paths, proprietary prompts, or recent-session content.
- Replace real values with obvious placeholders such as `<resource>`, `<deployment-name>`, or `REDACTED`.
- Review every generated image visually and search the source text for secrets before publishing.

## Recommended workflow

1. Parse the article and make an asset checklist.
2. Render assets from sanitized, article-specific data using a deterministic tool such as Pillow, SVG, or a browser screenshot.
3. Open or inspect each PNG at its final size and correct overflow, contrast, and illegible text.
4. Keep the PNGs beside the article without embedding them in the Markdown.
5. Report the generated filenames and any source elements intentionally not rendered.

## Publish every completed change

- After completing any repository change, commit it and push the current `main`
  branch to `origin`.
- If the repository is connected to a hosted article or documentation site,
  run that site's deployment step after pushing and confirm the published
  revision.
- Do not claim deployment is complete when this repository has no deployment
  workflow or hosting command available; report the push and the deployment
  limitation separately.
