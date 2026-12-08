# Plan

## Scope
Implement the published interfaces in `CartDomain`, `CatalogData`, and `ShoppingApp`, fix the target
dependencies in `Package.swift`, implement the bonus discount checkout, and add tests for each rubric category.

## Module responsibilities
- **CartDomain** (no dependencies): `Product`, `Cart`, cart validation/overflow rules, `DiscountStrategy`, `checkoutTotal`.
- **CatalogData** (→ CartDomain): `CatalogSource` protocol, `LocalCatalog` (decodes injected `Data`),
  `RemoteCatalog` (calls injected fetch closure once per `load()`, then decodes). Shared private JSON decoder helper.
- **ShoppingApp** (→ CartDomain, CatalogData): `Shop` presentation state — holds the injected source,
  exposes `catalogState`, and delegates cart operations.

## Milestones
1. Fix manifest: `CatalogData` → `[CartDomain]`, `ShoppingApp` → `[CartDomain, CatalogData]`.
2. Cart: add (validate, then append or increment with overflow check), remove (decrement / drop line), subtotal with
   `multipliedReportingOverflow` / `addingReportingOverflow`. All validation happens before mutation so failures leave state unchanged.
3. Catalogs: `JSONDecoder().decode([Product].self, ...)`; errors propagate untouched.
4. Shop: `reload()` sets `.loading` before calling the source, then `.loaded` / `.failed`; `add(id:)` only from `.loaded`.
5. Bonus: `checkoutTotal` calls the strategy once, validates `0...subtotal`.
6. Tests + docs.

## Acceptance checks
- `swift test` passes (starter `PublicTests` + new `BehaviorTests`).
- `swift package dump-package` shows exactly the required direct dependencies.
- `swift build` builds `ShopDemo`.
