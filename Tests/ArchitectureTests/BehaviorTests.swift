import XCTest
import Foundation
import CartDomain
import CatalogData
import ShoppingApp

private struct TestError: Error {}
private let apple = Product(id: "a", name: "Apple", priceCents: 125)
private let tea = Product(id: "t", name: "Tea", priceCents: 340)

final class CartBehaviorTests: XCTestCase {
    func testOrderQuantityAndRemoval() throws {
        var cart = Cart()
        XCTAssertEqual(cart.lines, [])
        try cart.add(apple); try cart.add(tea); try cart.add(apple)
        XCTAssertEqual(cart.lines, [CartLine(product: apple, quantity: 2), CartLine(product: tea, quantity: 1)])
        XCTAssertEqual(try cart.subtotalCents(), 590)
        try cart.remove(id: "a")
        XCTAssertEqual(cart.lines.first, CartLine(product: apple, quantity: 1))
        try cart.remove(id: "a")
        XCTAssertEqual(cart.lines, [CartLine(product: tea, quantity: 1)])
        try cart.add(apple)
        XCTAssertEqual(cart.lines.map(\.product.id), ["t", "a"])
        XCTAssertThrowsError(try cart.remove(id: "zzz")) { XCTAssertEqual($0 as? CartError, .unknownProduct) }
        XCTAssertEqual(cart.lines.map(\.product.id), ["t", "a"])
    }

    func testValidationLeavesCartUnchanged() throws {
        var cart = Cart()
        try cart.add(apple)
        let invalid = [
            Product(id: "", name: "X", priceCents: 1),
            Product(id: "x", name: "", priceCents: 1),
            Product(id: "x", name: "X", priceCents: -1),
            Product(id: "a", name: "Apple", priceCents: 999),
            Product(id: "a", name: "Other", priceCents: 125),
        ]
        for product in invalid {
            XCTAssertThrowsError(try cart.add(product)) { XCTAssertEqual($0 as? CartError, .invalidProduct) }
            XCTAssertEqual(cart.lines, [CartLine(product: apple, quantity: 1)])
        }
        try cart.add(Product(id: "w", name: "   ", priceCents: 0))
        XCTAssertEqual(cart.lines.count, 2)
    }

    func testSubtotalOverflow() throws {
        var cart = Cart()
        try cart.add(Product(id: "big", name: "Big", priceCents: Int.max))
        try cart.add(Product(id: "one", name: "One", priceCents: 1))
        XCTAssertThrowsError(try cart.subtotalCents()) { XCTAssertEqual($0 as? CartError, .overflow) }
        var doubled = Cart()
        let big = Product(id: "big", name: "Big", priceCents: Int.max)
        try doubled.add(big); try doubled.add(big)
        XCTAssertThrowsError(try doubled.subtotalCents()) { XCTAssertEqual($0 as? CartError, .overflow) }
    }

    func testCheckoutDiscount() throws {
        struct Fixed: DiscountStrategy {
            let amount: Int
            func discountCents(for subtotalCents: Int) -> Int { amount }
        }
        final class Recording: DiscountStrategy {
            var received: [Int] = []
            func discountCents(for subtotalCents: Int) -> Int { received.append(subtotalCents); return subtotalCents / 10 }
        }
        var cart = Cart()
        try cart.add(apple); try cart.add(tea)
        let recording = Recording()
        XCTAssertEqual(try checkoutTotal(cart: cart, strategy: recording), 465 - 46)
        XCTAssertEqual(recording.received, [465])
        XCTAssertEqual(try checkoutTotal(cart: cart, strategy: Fixed(amount: 465)), 0)
        for bad in [-1, 466] {
            XCTAssertThrowsError(try checkoutTotal(cart: cart, strategy: Fixed(amount: bad))) {
                XCTAssertEqual($0 as? CheckoutError, .invalidDiscount)
            }
        }
        var overflowing = Cart()
        try overflowing.add(Product(id: "big", name: "Big", priceCents: Int.max))
        try overflowing.add(Product(id: "one", name: "One", priceCents: 1))
        XCTAssertThrowsError(try checkoutTotal(cart: overflowing, strategy: Fixed(amount: 0))) {
            XCTAssertEqual($0 as? CartError, .overflow)
        }
    }
}

final class CatalogBehaviorTests: XCTestCase {
    private let json = Data(#"[{"id":"t","name":"Tea","priceCents":340},{"id":"a","name":"Apple","priceCents":125}]"#.utf8)

    func testLocalCatalogDecodesInOrderAndFailsOnMalformed() throws {
        XCTAssertEqual(try LocalCatalog(data: json).load(), [tea, apple])
        XCTAssertEqual(try LocalCatalog(data: Data("[]".utf8)).load(), [])
        XCTAssertThrowsError(try LocalCatalog(data: Data("{oops".utf8)).load()) { XCTAssertTrue($0 is DecodingError) }
    }

    func testRemoteCatalogFetchesOncePerLoadAndPropagatesErrors() throws {
        var calls = 0
        let remote = RemoteCatalog { calls += 1; return self.json }
        XCTAssertEqual(calls, 0)
        XCTAssertEqual(try remote.load(), [tea, apple])
        XCTAssertEqual(calls, 1)
        _ = try remote.load()
        XCTAssertEqual(calls, 2)
        XCTAssertThrowsError(try RemoteCatalog { throw TestError() }.load()) { XCTAssertTrue($0 is TestError) }
        XCTAssertThrowsError(try RemoteCatalog { Data("nope".utf8) }.load()) { XCTAssertTrue($0 is DecodingError) }
    }
}

final class ShopBehaviorTests: XCTestCase {
    private final class Source: CatalogSource {
        var result: Result<[Product], Error>
        var calls = 0
        weak var shop: Shop?
        var observedStates: [CatalogState] = []
        init(_ result: Result<[Product], Error>) { self.result = result }
        func load() throws -> [Product] {
            calls += 1
            if let shop { observedStates.append(shop.catalogState) }
            return try result.get()
        }
    }

    func testLoadAndCartUpdates() throws {
        let source = Source(.success([apple, tea]))
        let shop = Shop(source: source)
        XCTAssertEqual(shop.catalogState, .idle)
        XCTAssertEqual(shop.cart.lines, [])
        XCTAssertThrowsError(try shop.add(id: "a")) { XCTAssertEqual($0 as? CartError, .unknownProduct) }
        shop.reload()
        XCTAssertEqual(source.calls, 1)
        XCTAssertEqual(shop.catalogState, .loaded([apple, tea]))
        try shop.add(id: "a"); try shop.add(id: "t"); try shop.add(id: "a")
        XCTAssertEqual(shop.cart.lines, [CartLine(product: apple, quantity: 2), CartLine(product: tea, quantity: 1)])
        XCTAssertThrowsError(try shop.add(id: "missing")) { XCTAssertEqual($0 as? CartError, .unknownProduct) }
        try shop.remove(id: "a")
        XCTAssertEqual(shop.cart.lines.first?.quantity, 1)
        source.result = .success([])
        shop.reload()
        XCTAssertEqual(shop.catalogState, .loaded([]))
        XCTAssertEqual(shop.cart.lines.count, 2)
    }

    func testLoadingObservableAndFailure() throws {
        let source = Source(.success([apple]))
        let shop = Shop(source: source)
        source.shop = shop
        shop.reload()
        try shop.add(id: "a")
        source.result = .failure(TestError())
        shop.reload()
        XCTAssertEqual(source.observedStates, [.loading, .loading])
        XCTAssertEqual(shop.catalogState, .failed)
        XCTAssertThrowsError(try shop.add(id: "a")) { XCTAssertEqual($0 as? CartError, .unknownProduct) }
        try shop.remove(id: "a")
        XCTAssertEqual(shop.cart.lines, [])
    }
}
