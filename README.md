# Omri's Repository

Personal jailbreak repository for Sileo / Zebra — Hebrew localizations, tweaks, and apps.

**Source:** https://korel2000.github.io/omrirepo/

## What's included

### Localization
Full Hebrew translation packs for various apps and tweaks.

### Tweaks / Apps
Ready-to-install tweaks and apps via Sileo (some are recommended to install through TrollStore).

## Add in Sileo
1. Sources → Edit → +  
2. Add: `https://korel2000.github.io/omrirepo/`  
3. Refresh

## Notes
- **Localization** packages replace language files (usually `en.lproj`) and do not create a separate Hebrew folder.
- Full apps packaged from IPA may crash if installed via Sileo — prefer **TrollStore** when available.
- After installing a translation: fully close the app / Respring if needed.

## Maintainer
Omri Guez · Korel2000

## Repository layout
- `debs/` – rootless packages (current version only; older ones are in the git history)
- `debs-rootful/` – rootful packages
- `depictions/`, `icons/` – Sileo package pages and icons
- `src/` – source code of the tweaks
- `tools/downloads.py` – download counts, from the files in the `packages` release (do not delete it)
- `tools/build_site.py` – rebuilds the package list in `index.html`

The package index and the website list are generated automatically on every push to `main`.
