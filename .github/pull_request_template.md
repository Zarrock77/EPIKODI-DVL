## What

<!-- What this pull request changes, and why. -->

<!-- Link the issues in the Development box: `Closes #` does nothing in a pull request to `dev`. -->
Issues: #

## How to check

<!-- Steps or commands a reviewer can run. -->

## Checklist

- [ ] The branch starts from `dev` and targets `dev`.
- [ ] Tests pass offline (`uv run pytest`, `flutter analyze`, `flutter test`) for the parts touched.
- [ ] The docs of the component are updated in `docs/<component>/`.
- [ ] Accessibility: `Semantics` on interactive widgets, visible focus, 4.5:1 contrast, 48 dp targets on mobile.
- [ ] No secret, API key or media file added.
- [ ] Known limits left on purpose are marked `shortcut:` in the code.
- [ ] A new AI tool, or a new kind of task given to one, is declared in the README (Use of AI).

## Not checked

<!-- What you could not test (OS, device, screen reader...), or "nothing". -->
