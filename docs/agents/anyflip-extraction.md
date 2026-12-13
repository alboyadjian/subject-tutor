# AnyFlip extraction

How to read pages from an AnyFlip flipbook (`online.anyflip.com/<user>/<book>/mobile/index.html`) with a browser subagent. These are learned facts; skip re-discovering them. Per-book details (URL, page offset, unit map) belong in a local notes file, `localdocs/subject_material/<subject>/SOURCE_NOTES.md`. Read that first if it exists, and add to it after each run.

## Facts about the viewer

- **Image-only pages.** Each page is one `.webp` `<img>` with a random alt ID. There is no text layer, no OCR and no selectable text, so the viewer's Search box finds nothing. The way to read a page is to **screenshot** it and read it visually. Skip DOM or text-extraction probing; it has been tried and gives nothing.
- **Spreads.** The page box shows the current spread as `112-113/277`: an even viewer page on the left, odd on the right. Next Page moves one spread (two pages).
- **Navigation.** Type a page number into the page box to jump. Use Next Page to step through.
- **Legibility.** A screenshot of a full spread at the default viewport is readable without zooming, including hint boxes and diagram labels. Take one screenshot per spread.
- **Ads.** A bottom banner and occasional `#google_vignette` overlays appear. Close them (there's an ✕ button) before taking the screenshot.
- **Viewer vs. printed numbers.** Printed page = viewer page − an offset that's fixed for each book (covers and front matter). Read the printed number at the foot of one spread to work out the offset, and record it in `SOURCE_NOTES.md`.
- **Access.** AnyFlip books are public and need no login. A Google Classroom post linking to one redirects to `accounts.google.com`, which agents are blocked from. The user signs in there themselves, but the agent can open the AnyFlip URL directly.

## Running the extraction

1. **Use the user's existing tab** if the book is already open, so their place is kept. Give the subagent the URL, the viewer range and the offset.
2. **Batch about 6 spreads per subagent call.** Model quota errors (429) have killed subagents partway through a run, and a dead subagent's unreported notes are lost. A small batch caps that loss. If a subagent dies, find the last spread it reached by searching its transcript for the `NNN-NNN/277` page-box readings, then restart from the first spread whose notes weren't reported.
3. **Brief each subagent** to return, for each spread:
   - the screenshot path, labelled with its viewer pages
   - the printed page numbers
   - paraphrased notes in the fields listed in [`source-material.md`](source-material.md) step 2
4. **Find the screenshots** under `<appDataDir>/brain/<subagent-conversation-id>/browser_sandbox/screenshots/`. Read them with `read_file` to verify the notes.

Done when every spread in the range has a reported notes block and a screenshot path.
