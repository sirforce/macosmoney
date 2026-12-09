# MacMoney 0.13.0 — Portfolio Update Brief

**Date:** December 8, 2026
**Release:** `v0.13.0` (signed & notarized macOS release + Sparkle auto-update)
**Repository:** https://github.com/sirforce/macosmoney
**Structured Project Data:** [`docs/project-page/project.json`](project.json)

---

## Executive Summary (for the Project Card / Hero Copy)

**MacMoney 0.13.0** turns MacMoney's sole-proprietor bookkeeping into a complete end-to-end tax-prep workflow across checking accounts, credit cards, and itemized purchases—while introducing a cross-app tagging system and multi-business accounting. Users can now bulk-classify and tag transactions across ledgers with full undo, run saved payee rules on bank imports, roll itemized purchase items directly into per-business Schedule C and Profit & Loss reports without double-counting, audit their tax year for IRS red flags, and export a complete accountant-ready package (multi-CSV folder + printable PDF summary + separate NY/State tax items).

## Updated Project Metrics

| Metric | Previous (`0.11`) | Current (`0.13.0`) |
|---|---|---|
| Swift in app | ~13,000 lines | ~18,700 lines |
| Unit tests | 68 | 77 |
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

### 5. Zero-Friction Upgrades & Backward-Compatible Backups
- All new schema additions (`Tag`, `PayeeRule`, `Business.isArchived`, optional `tagUUIDs`) follow CloudKit-compatible lightweight migration rules and are covered by automated encrypted round-trip and genuine legacy-backup restore tests.

## Suggested Changelog / Timeline Entry for Portfolio Site

> **Dec 2026 — MacMoney 0.13.0:** Shipped cross-app colored tags and tag management, multi-business itemized purchase roll-ups into Schedule C & P&L, multiselect bulk classification and saved payee rules across checking and credit card registers, and a Tax Prep hub with a Schedule C pre-flight audit and printable PDF + multi-CSV Accountant Export Package.
