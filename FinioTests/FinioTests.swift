//
//  FinioTests.swift
//  FinioTests
//
//  Created by 狄弘辉 on 2026/5/3.
//

import XCTest
import CoreGraphics
@testable import Finio

final class FinioTests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    func testExample() throws {
        // This is an example of a functional test case.
        // Use XCTAssert and related functions to verify your tests produce the correct results.
        // Any test you write for XCTest can be annotated as throws and async.
        // Mark your test throws to produce an unexpected failure when your test encounters an uncaught error.
        // Mark your test async to allow awaiting for asynchronous code to complete. Check the results with assertions afterwards.
        // XCTest Documentation
        // https://developer.apple.com/documentation/xctest
    }

    func testPerformanceExample() throws {
        // This is an example of a performance test case.
        measure {
            // Put the code you want to measure the time of here.
        }
    }

    func testWeChatSummaryRowsAreIgnored() throws {
        let lines = [
            "7月15日 星期一",
            "总支出 ¥128.50",
            "共3笔交易"
        ]

        let parsed = FOTransactionParser.parse(lines: lines)

        XCTAssertTrue(parsed.isEmpty)
    }

    func testDetailedWeChatTransactionIsParsed() throws {
        let lines = [
            "7月15日 星期一",
            "瑞幸咖啡",
            "微信零钱 11:24",
            "-¥18.00"
        ]

        let parsed = FOTransactionParser.parse(lines: lines)

        XCTAssertEqual(parsed.count, 1)
        XCTAssertEqual(parsed.first?.note, "瑞幸咖啡")
        XCTAssertEqual(parsed.first?.amount, Decimal(string: "18.00"))
        XCTAssertEqual(parsed.first?.currency, "CNY")
    }

    func testMultiDayWeChatLedgerParsesBothSections() throws {
        let lines = [
            "5月4日 昨天 出 124.50 入 0.00",
            "购物",
            "18:06 | 扫二维码付款-给水产13号",
            "-37.00",
            "交通",
            "16:21 | 北京世纪金源停车场",
            "-25.50",
            "5月3日 星期日 出 328.56 入 0.00",
            "亲属卡",
            "20:02 | 亲属卡交易-向阳花木",
            "-1.00",
            "转账",
            "14:35 | 转账-转给李星星",
            "-268.00"
        ]

        let parsed = FOTransactionParser.parse(lines: lines)

        XCTAssertEqual(parsed.count, 4)
        XCTAssertEqual(parsed[0].date.formatted(date: .numeric, time: .omitted), "2026/5/4")
        XCTAssertEqual(parsed[1].date.formatted(date: .numeric, time: .omitted), "2026/5/4")
        XCTAssertEqual(parsed[2].date.formatted(date: .numeric, time: .omitted), "2026/5/3")
        XCTAssertEqual(parsed[3].date.formatted(date: .numeric, time: .omitted), "2026/5/3")
    }

    func testSingleRowWeChatTransactionIsParsedFromRowFeatures() throws {
        let lines = [
            FOOCRTextLine(text: "餐饮", boundingBox: CGRect(x: 0.06, y: 0.80, width: 0.10, height: 0.03)),
            FOOCRTextLine(text: "瑞幸咖啡 微信零钱 11:24", boundingBox: CGRect(x: 0.20, y: 0.80, width: 0.46, height: 0.03)),
            FOOCRTextLine(text: "-18.00", boundingBox: CGRect(x: 0.86, y: 0.80, width: 0.10, height: 0.03))
        ]

        let parsed = FOTransactionParser.parse(lines: lines)

        XCTAssertEqual(parsed.count, 1)
        XCTAssertEqual(parsed.first?.amount, Decimal(string: "18.00"))
        XCTAssertEqual(parsed.first?.category, .food)
    }

}
