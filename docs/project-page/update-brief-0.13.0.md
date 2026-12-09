# MacMoney 0.13.0 / 0.13.1 — Portfolio Update Brief

**Date:** December 9, 2026
**Release:** `v0.13.1` (includes all `v0.13.0` features + multi-Mac backup hardening; signed & notarized macOS release + Sparkle auto-update)
**Repository:** https://github.com/sirforce/macosmoney
**Structured Project Data:** [`docs/project-page/project.json`](project.json)

---

## Executive Summary (for the Project Card / Hero Copy)

**MacMoney 0.13.0** turns MacMoney's sole-proprietor bookkeeping into a complete end-to-end tax-prep workflow across checking accounts, credit cards, and itemized purchases—while introducing a cross-app tagging system and multi-business accounting. Users can now bulk-classify and tag transactions across ledgers with full undo, run saved payee rules on bank imports, roll itemized purchase items directly into per-business Schedule C and Profit & Loss reports without double-counting, audit their tax year for IRS red flags, and export a complete accountant-ready package (multi-CSV folder + printable PDF summary + separate NY/State tax items).

## Updated Project Metrics

| Metric | Previous (`0.11`) | Current (`0.13.1`) |
|---|---|---|
| Swift in app | ~13,000 lines | ~18,800 lines |
| Unit tests | 68 | 80 |
| SwiftData models | 19 | 21 (`+Tag`, `+PayeeRule`) |
| Distribution | Manual DMG | Developer ID signed, Apple notarized, Sparkle EdDSA auto-updates |

## What's New to Highlight on the Project Site

### 1. Global Tags & Tag Management
- Colored, multi-assignable custom tags shared across **both Purchase Items and Register Transactions**.
- Dedicated **Tags** sidebar page with two modes: a sortable **All Tags** overview table (Name, Color, Notes, Purchases, Transactions, Deduplicated Items, Net Total, Created) and a **By Tag** explorer with inline editing, merging, deletion, and bulk item untagging.
- Fast inline tagging everywhere: token/chip editor with type-to-create, **`T`** quick-tag popover, right-click **`Tags ▸ New Tag…`** with native macOS checkmarks, colored tag pills in the custom `NSTableView` (`FastTable`), and multi-tag filtering (**Match Any / Match All / Untagged**).

### 2. Multi-Business Accounting & Itemized Purchase Roll-Up
- Fixed multi-business assignment across Purchases so individual items within a single Amazon or retail order can belong to **different active businesses or personal**.
- Added **Active / Inactive** business status so past businesses stay out of pickers while keeping historical Schedule C and Profit & Loss reports accessible.
- Added a dedicated **Purchases** tab inside each business and integrated non-returned business purchase items directly into **Schedule C**, **Profit & Loss**, and **All Businesses** using the **linked charge date** (automatically replacing reviewed linked card charges to eliminate double-counting).

### 3. Ledger Multiselect, Bulk Classification, & Saved Payee Rules
- Upgraded checking and credit card registers from single-row selection to full **multiselect** (`Shift`/`⌘`-click, `⌘A`) with a bottom **Bulk Action Bar**, right-click bulk menus, **`B`/`P`/`T`** shortcuts, and single-step **`⌘Z`** undo for entire batches.
- Added **Business/Review status** filters (`Unreviewed`, `Business`, `Personal`, `Missing Schedule C line`), **Tax Year** and **Custom Date Range** filters, visible sortable **Business**, **Line**, and **Tags** columns, and filtered CSV export across Registers, Find Transactions, and Payees.
- Added **Saved Payee Rules** (exact or substring match) that auto-classify newly imported bank/card transactions and run on demand over unreviewed entries without ever overwriting already-reviewed items.

### 4. Tax Prep Hub, Schedule C Pre-Flight Audit, & Accountant Export Package
- New **Tax Prep** page under Business (plus a live audit badge inside every business's Schedule C):
  - **Review Progress**: per-account checking & credit card completion bars with one-click jump into that register filtered to unreviewed items.
  - **Pre-Flight Audit**: checks for missing Schedule C lines, unreviewed mixed-account entries, unreviewed linked purchases, single expenses ≥ $2,500 (IRS de minimis safe harbor), meals/travel missing business purpose/memo, possible duplicates, unlinked business purchases, and transfers with tax lines.
  - **Category & Line Matrix**: side-by-side summary across checking, credit cards, and itemized purchases.
  - **NY / State Tax Tracking & Accountant Export Package**: one-click NY/State starter tags and a folder exporter generating Schedule C, P&L, unified transaction & purchase detail (including tags and receipt filenames), vehicles, assets, separate state-tax items, and a native CoreGraphics-rendered **printable US-Letter PDF summary**.

### 5. Zero-Friction Upgrades & Multi-Mac Safe Backups (`0.13.1`)
- All new schema additions (`Tag`, `PayeeRule`, `Business.isArchived`, optional `tagUUIDs`) follow CloudKit-compatible lightweight migration rules and are covered by automated encrypted round-trip and genuine legacy-backup restore tests.
- **Multi-Mac shared backup learning:** Real-world testing across two Macs sharing an iCloud Drive backup folder uncovered a subtle UX and retention trap—updating MacMoney on a second Mac wrote unlabelled automatic backups on top of the primary Mac's history and shared a single global `keep N` pruning pool. `0.13.1` embeds each Mac's sanitized name into backup filenames and the Backups/Restore UI (`This Mac` vs. other Macs), scopes automatic retention pruning per Mac, skips redundant quit-time automatic backups when a restore is staged, and explicitly flushes `ModelContext` before quit snapshots.
- **Release packaging learning:** Hardened the DMG builder in `tools/release/release.sh` with a `-nobrowse` writable APFS image and `-force` detach fallback before UDZO conversion to eliminate macOS `Resource busy` unmount failures when CoreSimulator or Spotlight inspects newly mounted volumes.

## New & Refreshed Marketing Screenshots (33 Total, OCR-Verified)

All 33 screenshots in `docs/screenshots/` (1920×1200 PNG, generated from synthetic `--demo` data and OCR-verified clean) have been regenerated for `0.13.1`, including **7 brand-new showcase screenshots** and refreshed versions of `purchases-itemized.png`, `schedule-c.png`, and `backups.png`:

- **Tags Overview:** `docs/screenshots/tags-overview.png` — sortable All Tags management table with 7 color-coded tags, purchase & register counts, deduplicated item counts, and net totals
- **By Tag Explorer:** `docs/screenshots/tags-by-tag.png` — mixed purchase items and register transactions with multi-tag pills (`Equipment` + `State Sales Tax`) and automatic linked-charge deduplication
- **Register Multiselect & Bulk Actions:** `docs/screenshots/register-bulk-tags.png` — 4 selected rows with colored tag pills, `Business` and `Line` columns, and the floating Bulk Action Bar with `⌘Z` undo
- **Business Purchases Tab:** `docs/screenshots/business-purchases.png` — per-business itemized purchase list rolling into Schedule C
- **Tax Prep — Review Progress:** `docs/screenshots/tax-prep-progress.png` — per-account completion bars with one-click `Review Unreviewed…` jump buttons and Accountant Package export
- **Tax Prep — Pre-Flight Audit:** `docs/screenshots/tax-prep-audit.png` — Schedule C accuracy audit flagging unreviewed mixed-account entries and meals/travel missing business purpose
- **Tax Prep — Payee Rules:** `docs/screenshots/tax-prep-rules.png` — saved exact/contains vendor classification rules with business %, Schedule C lines, and tags
- **Refreshed Highlights:** `docs/screenshots/purchases-itemized.png` (inline multi-business picker + tag token editor), `docs/screenshots/schedule-c.png` (`Audit Clear` badge + `Accountant Package…` + tag filter), and `docs/screenshots/backups.png` (new **Mac** column with multi-Mac labeled backups)

All 33 entries are registered in [`docs/project-page/project.json`](project.json) with titles, captions, alt text, groups, and dimensions (`links.rawBase` = `https://raw.githubusercontent.com/sirforce/macosmoney/main/`).

## Suggested Changelog / Timeline Entry for Portfolio Site

> **Dec 2026 — MacMoney 0.13.1:** Shipped cross-app colored tags and tag management, multi-business itemized purchase roll-ups into Schedule C & P&L, multiselect bulk classification and saved payee rules across checking and credit card registers, a Tax Prep hub with a Schedule C pre-flight audit and printable PDF + multi-CSV Accountant Export Package, and multi-Mac labeled/per-Mac-pruned backups for shared iCloud Drive folders.
