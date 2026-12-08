import XCTest
import Foundation
import CartDomain
import CatalogData
import ShoppingApp

private struct EdgeError: Error {}
private struct StaticSource: CatalogSource {
    let products: [Product]
    func load() throws -> [Product] { products }
}
private struct FixedDiscount: DiscountStrategy {
    let amount: Int
    func discountCents(for subtotalCents: Int) -> Int { amount }
}

final class CartEdgeCaseTests: XCTestCase {
    func testEmptyCartSubtotalAndRemoval() {
        var cart = Cart()
        XCTAssertEqual(try cart.subtotalCents(), 0)
        XCTAssertThrowsError(try cart.remove(id: "a")) { XCTAssertEqual($0 as? CartError, .unknownProduct) }
        XCTAssertEqual(cart.lines, [])
    }

    func testConflictingIDAllowedAfterOriginalRemoved() throws {
        var cart = Cart()
        try cart.add(Product(id: "a", name: "Apple", priceCents: 125))
        try cart.remove(id: "a")
        let replacement = Product(id: "a", name: "Avocado", priceCents: 200)
        try cart.add(replacement)
        XCTAssertEqual(cart.lines, [CartLine(product: replacement, quantity: 1)])
    }

    func testIDsAreCaseSensitive() throws {
        var cart = Cart()
        try cart.add(Product(id: "a", name: "Apple", priceCents: 1))
        try cart.add(Product(id: "A", name: "Other", priceCents: 2))
        XCTAssertEqual(cart.lines.count, 2)
    }

    func testInvalidProductOnEmptyCartLeavesItEmpty() {
        var cart = Cart()
        XCTAssertThrowsError(try cart.add(Product(id: "a", name: "A", priceCents: Int.min))) {
            XCTAssertEqual($0 as? CartError, .invalidProduct)
        }
        XCTAssertEqual(cart.lines, [])
    }

    func testProductEncodesWithExactKeys() throws {
        let data = try JSONEncoder().encode(Product(id: "a", name: "Apple", priceCents: 125))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["id", "name", "priceCents"])
    }
}

final class CatalogEdgeCaseTests: XCTestCase {
    private func assertDecodingFails(_ json: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try LocalCatalog(data: Data(json.utf8)).load(), file: file, line: line) {
            XCTAssertTrue($0 is DecodingError, file: file, line: line)
        }
    }

    func testDecodingFailures() {
        assertDecodingFails("")
        assertDecodingFails(#"{"id":"a","name":"A","priceCents":1}"#)
        assertDecodingFails(#"[{"id":"a","name":"A"}]"#)
        assertDecodingFails(#"[{"id":"a","name":"A","price":1}]"#)
        assertDecodingFails(#"[{"id":"a","name":"A","priceCents":"1"}]"#)
        assertDecodingFails(#"[{"id":"a","name":"A","priceCents":1.5}]"#)
    }

    func testNoValidationBeyondDecoding() throws {
        let json = #"[{"id":"","name":"","priceCents":-5},{"id":"x","name":"X","priceCents":1,"extra":true}]"#
        XCTAssertEqual(try LocalCatalog(data: Data(json.utf8)).load(),
                       [Product(id: "", name: "", priceCents: -5), Product(id: "x", name: "X", priceCents: 1)])
    }

    func testRemoteDoesNotDecodeAfterTransportFailure() {
        var calls = 0
        let remote = RemoteCatalog { calls += 1; throw EdgeError() }
        XCTAssertThrowsError(try remote.load())
        XCTAssertThrowsError(try remote.load())
        XCTAssertEqual(calls, 2)
    }
}

final class ShopEdgeCaseTests: XCTestCase {
    func testAddUsesFirstProductWithDuplicateID() throws {
        let first = Product(id: "a", name: "First", priceCents: 1)
        let shop = Shop(source: StaticSource(products: [first, Product(id: "a", name: "Second", priceCents: 2)]))
        shop.reload()
        try shop.add(id: "a")
        XCTAssertEqual(shop.cart.lines, [CartLine(product: first, quantity: 1)])
    }

    func testInvalidCatalogProductRejectedByCart() {
        let shop = Shop(source: StaticSource(products: [Product(id: "bad", name: "Bad", priceCents: -1)]))
        shop.reload()
        XCTAssertThrowsError(try shop.add(id: "bad")) { XCTAssertEqual($0 as? CartError, .invalidProduct) }
        XCTAssertEqual(shop.cart.lines, [])
    }

    func testPriceChangeAfterReloadConflictsWithCartLine() throws {
        final class Changing: CatalogSource {
            var products: [Product]
            init(_ products: [Product]) { self.products = products }
            func load() throws -> [Product] { products }
        }
        let original = Product(id: "a", name: "Apple", priceCents: 100)
        let source = Changing([original])
        let shop = Shop(source: source)
        shop.reload()
        try shop.add(id: "a")
        source.products = [Product(id: "a", name: "Apple", priceCents: 150)]
        shop.reload()
        XCTAssertThrowsError(try shop.add(id: "a")) { XCTAssertEqual($0 as? CartError, .invalidProduct) }
        XCTAssertEqual(shop.cart.lines, [CartLine(product: original, quantity: 1)])
    }

    func testRecoversFromFailureOnNextReload() throws {
        final class Flaky: CatalogSource {
            var fail = true
            func load() throws -> [Product] {
                if fail { throw EdgeError() }
                return [Product(id: "a", name: "Apple", priceCents: 1)]
            }
        }
        let source = Flaky()
        let shop = Shop(source: source)
        shop.reload()
        XCTAssertEqual(shop.catalogState, .failed)
        source.fail = false
        shop.reload()
        try shop.add(id: "a")
        XCTAssertEqual(shop.cart.lines.count, 1)
    }

    func testRemoveFromIdleShop() {
        let shop = Shop(source: StaticSource(products: []))
        XCTAssertThrowsError(try shop.remove(id: "a")) { XCTAssertEqual($0 as? CartError, .unknownProduct) }
        XCTAssertEqual(shop.catalogState, .idle)
    }
}

final class CheckoutEdgeCaseTests: XCTestCase {
    func testEmptyCartCheckout() {
        XCTAssertEqual(try checkoutTotal(cart: Cart(), strategy: FixedDiscount(amount: 0)), 0)
        XCTAssertThrowsError(try checkoutTotal(cart: Cart(), strategy: FixedDiscount(amount: 1))) {
            XCTAssertEqual($0 as? CheckoutError, .invalidDiscount)
        }
    }

    func testStrategyNotCalledWhenSubtotalOverflows() throws {
        final class Counting: DiscountStrategy {
            var calls = 0
            func discountCents(for subtotalCents: Int) -> Int { calls += 1; return 0 }
        }
        var cart = Cart()
        try cart.add(Product(id: "big", name: "Big", priceCents: Int.max))
        try cart.add(Product(id: "one", name: "One", priceCents: 1))
        let strategy = Counting()
        XCTAssertThrowsError(try checkoutTotal(cart: cart, strategy: strategy)) { XCTAssertEqual($0 as? CartError, .overflow) }
        XCTAssertEqual(strategy.calls, 0)
    }

    func testExtremeDiscounts() throws {
        var cart = Cart()
        try cart.add(Product(id: "a", name: "A", priceCents: 100))
        for bad in [Int.min, Int.max] {
            XCTAssertThrowsError(try checkoutTotal(cart: cart, strategy: FixedDiscount(amount: bad))) {
                XCTAssertEqual($0 as? CheckoutError, .invalidDiscount)
            }
        }
    }
}
