# Agent worklog

## Tool
Claude Code (model: Claude Opus 5.5), run from the repository root in the terminal.

## Prompt 1 — "lets do the task in this folder"

**What the agent did**
1. Read `README.md`, `TASKS_AND_GRADES.md`, `Package.swift`, all sources, and the starter tests.
2. Edited `Package.swift` to add the two missing target dependencies.
3. Implemented `Cart` (add/remove/subtotal with validation and overflow checks), `checkoutTotal` (bonus),
   `LocalCatalog` / `RemoteCatalog`, and `Shop`. No public declarations were renamed or removed.
4. Added `Tests/ArchitectureTests/BehaviorTests.swift` (8 tests) covering every rubric category.
5. Wrote `PLAN.md` and a first version of this worklog.

**Decisions**
- "Identical product" = full `Product` equality (id, name, price); same ID with any differing field is `invalidProduct`.
- Validation and overflow checks run before any mutation, so thrown errors never change the cart.
- `Shop` is a class, so a test source can hold a weak reference to it and observe `.loading` during `load()`.

**Verification:** `swift test` — 10 tests, 0 failures. `swift package dump-package` — CartDomain `[]`,
CatalogData `[CartDomain]`, ShoppingApp `[CartDomain, CatalogData]`.

## Prompt 2 — "Compare the code against every requirement in TASKS_AND_GRADES.md and list anything that might be missing"

**Output:** a requirement-by-requirement checklist for all five categories plus the bonus; no missing code requirements found.
`swift build` confirmed `ShopDemo` also builds. Flagged non-code risks:
- The folder was not yet a git repository / no commit to submit.
- My test class names could collide with staff test class names if staff add files alongside mine.
- The worklog must reflect my own actual use.

Confirmed `.gitignore` already excludes `.build/`.

## Prompt 3 — "What edge cases could the hidden staff tests check? Are they all covered"

**Output:** listed edge cases per category. Implementation already handled all of them; the agent added
`Tests/ArchitectureTests/EdgeCaseTests.swift` (16 tests) for the ones not yet tested, e.g.:
- empty cart subtotal/removal, case-sensitive IDs, conflicting ID allowed after the original is removed, `Int.min` price;
- `Product` encodes with exactly `id`, `name`, `priceCents`;
- decoding failures (empty data, top-level object, missing/renamed key, string or fractional price); no validation beyond decoding;
- shop uses first product for duplicate IDs, catalog price change after reload conflicts with the cart line, recovery after a failed reload, remove while idle;
- empty-cart checkout, `Int.min`/`Int.max` discounts, strategy not called when subtotal overflows.

Noted that quantity overflow in `add` cannot be reached through the public API (would need ~9.2 × 10¹⁸ adds).

**Verification:** `swift test` — 26 tests, 0 failures. No production code changed.

## Prompt 4 — "Review the changes for bugs"

**Output:** reviewed `Package.swift`, `Cart.swift`, `Catalog.swift`, `Shop.swift`, and both test files. No bugs found.
Notes (not bugs): possible test-class name collision with staff tests; `ShopDemo` only refreshes through its
`revision` counter (provided shell, not graded); `swift run ShopDemo` had not been launched yet, only built.

## Prompt 5 — "Intentionally break one rule in Cart and show that my tests catch it"

**What the agent did:** backed up `Cart.swift`, deleted the identity check
`guard line.product == product else { throw CartError.invalidProduct }`, and ran `swift test`.

**Result:** 26 tests, 6 assertion failures in 2 tests:
- `CartBehaviorTests.testValidationLeavesCartUnchanged` — conflicting products were accepted and changed the cart.
- `ShopEdgeCaseTests.testPriceChangeAfterReloadConflictsWithCartLine` — cart became `Apple 150¢ × 2` instead of staying `Apple 100¢ × 1`.

Restored the backup and re-ran: 26 tests, 0 failures.

## Current verification
- `swift test`: 26 tests, 0 failures.
- `swift build`: all targets build, including `ShopDemo`.
- Direct target dependencies match the rubric exactly.
