import CoreGraphics
@testable import NitsyCore
import XCTest

/// Frames are the ones seen on macOS 27.3 with a 2560×1440 main display and two more to its right.
final class MenuBarIconPlaceTests: XCTestCase {
    private let screens = [
        MenuBarIconPlace.Screen(frame: CGRect(x: 0, y: 0, width: 2560, height: 1440), barHeight: 30),
        MenuBarIconPlace.Screen(frame: CGRect(x: 2560, y: 360, width: 810, height: 1080), barHeight: 30),
        MenuBarIconPlace.Screen(frame: CGRect(x: 2560, y: -408, width: 1024, height: 768), barHeight: 30),
    ]
    private let real = CGRect(x: 1530, y: 1410, width: 29, height: 30)
    private let atRightEdge = CGRect(x: 2531, y: 1410, width: 29, height: 30)
    private let parked = CGRect(x: 0, y: -30, width: 29, height: 30)

    func testARealFrameIsBelievableAndTheWrongOnesAreNot() {
        XCTAssertEqual(MenuBarIconPlace.believableScreen(for: real, among: screens), 0)
        XCTAssertNil(MenuBarIconPlace.believableScreen(for: atRightEdge, among: screens))
        // Against the third display's right edge, and across the main display and the third one.
        XCTAssertNil(MenuBarIconPlace.believableScreen(for: CGRect(x: 3555, y: 330, width: 29, height: 30), among: screens))
        XCTAssertNil(MenuBarIconPlace.believableScreen(for: CGRect(x: 2549, y: 330, width: 34, height: 30), among: screens))
        XCTAssertNil(MenuBarIconPlace.believableScreen(for: CGRect(x: 2526, y: 330, width: 34, height: 30), among: screens))
        XCTAssertNil(MenuBarIconPlace.believableScreen(for: parked, among: screens))
        XCTAssertNil(MenuBarIconPlace.believableScreen(for: .zero, among: screens))
    }

    func testAClickOnARightFrameKeepsIt() {
        let answer = MenuBarIconPlace.forMenu(reported: [real, parked], remembered: [:], pointer: CGPoint(x: 1549, y: 1425),
                                              activeScreen: 0, screens: screens)
        XCTAssertEqual(answer, .init(frame: real, source: .reported, screen: 0))
    }

    func testAClickWithAWrongFrameUsesTheRememberedOne() {
        let answer = MenuBarIconPlace.forMenu(reported: [atRightEdge], remembered: [0: real], pointer: CGPoint(x: 1549, y: 1425),
                                              activeScreen: 0, screens: screens)
        XCTAssertEqual(answer, .init(frame: real, source: .remembered, screen: 0))
    }

    func testAClickWithNothingRememberedGoesByThePointer() {
        let answer = MenuBarIconPlace.forMenu(reported: [atRightEdge], remembered: [:], pointer: CGPoint(x: 1549, y: 1425),
                                              activeScreen: 0, screens: screens)
        XCTAssertEqual(answer?.source, .pointer)
        XCTAssertEqual(answer?.frame, CGRect(x: 1534.5, y: 1410, width: 29, height: 30))
    }

    func testAClickAwayFromTheRememberedFrameGoesByThePointer() {
        // The icon has moved since: other icons came or went.
        let answer = MenuBarIconPlace.forMenu(reported: [atRightEdge], remembered: [0: real], pointer: CGPoint(x: 1300, y: 1425),
                                              activeScreen: 0, screens: screens)
        XCTAssertEqual(answer?.source, .pointer)
        XCTAssertEqual(answer?.frame.midX, 1300)
    }

    func testAClickOnAnotherDisplaysBarIsPlacedThere() {
        let answer = MenuBarIconPlace.forMenu(reported: [CGRect(x: 3341, y: 1410, width: 29, height: 30)], remembered: [0: real],
                                              pointer: CGPoint(x: 3000, y: 1428), activeScreen: 1, screens: screens)
        XCTAssertEqual(answer?.source, .pointer)
        XCTAssertEqual(answer?.screen, 1)
    }

    func testOpenedFromTheKeyboardKeepsARightFrameWhereverThePointerIs() {
        for pointer in [CGPoint(x: 800, y: 600), CGPoint(x: 400, y: 1430)] {
            let answer = MenuBarIconPlace.forMenu(reported: [real], remembered: [:], pointer: pointer, activeScreen: 0, screens: screens)
            XCTAssertEqual(answer, .init(frame: real, source: .reported, screen: 0))
        }
    }

    func testOpenedFromTheKeyboardWithAWrongFrameUsesTheActiveScreensMemory() {
        let pointer = CGPoint(x: 800, y: 600)
        XCTAssertEqual(MenuBarIconPlace.forMenu(reported: [atRightEdge], remembered: [0: real], pointer: pointer, activeScreen: 0, screens: screens),
                       .init(frame: real, source: .remembered, screen: 0))
        XCTAssertNil(MenuBarIconPlace.forMenu(reported: [atRightEdge], remembered: [:], pointer: pointer, activeScreen: 0, screens: screens))
    }

    func testThePopupUsesARightFrameThenTheMemoryThenNothing() {
        XCTAssertEqual(MenuBarIconPlace.forPopup(on: 0, reported: [real], remembered: [:], screens: screens), real)
        XCTAssertEqual(MenuBarIconPlace.forPopup(on: 0, reported: [atRightEdge], remembered: [0: real], screens: screens), real)
        XCTAssertNil(MenuBarIconPlace.forPopup(on: 0, reported: [atRightEdge], remembered: [:], screens: screens))
        XCTAssertNil(MenuBarIconPlace.forPopup(on: 1, reported: [real], remembered: [0: real], screens: screens))
        // Hidden by a menu bar manager: no window of the icon's is on any screen, so the memory is not used either.
        XCTAssertNil(MenuBarIconPlace.forPopup(on: 0, reported: [CGRect(x: -4000, y: 1410, width: 29, height: 30)], remembered: [0: real],
                                               screens: screens))
    }

    func testATallerMenuBarAndADisplayLeftOfTheMainOneWork() {
        // A notched built-in display (37 pt bar) left of the main display, so its x is negative.
        let laptop = MenuBarIconPlace.Screen(frame: CGRect(x: -1512, y: 0, width: 1512, height: 982), barHeight: 37)
        let all = [screens[0], laptop]
        let icon = CGRect(x: -400, y: 945, width: 30, height: 37)
        XCTAssertEqual(MenuBarIconPlace.believableScreen(for: icon, among: all), 1)
        XCTAssertNil(MenuBarIconPlace.believableScreen(for: CGRect(x: -30, y: 945, width: 30, height: 37), among: all))
        let answer = MenuBarIconPlace.forMenu(reported: [CGRect(x: 2531, y: 1410, width: 30, height: 30)], remembered: [1: icon],
                                              pointer: CGPoint(x: -385, y: 960), activeScreen: 1, screens: all)
        XCTAssertEqual(answer, .init(frame: icon, source: .remembered, screen: 1))
    }

    func testTheWindowHangsFromTheIconsLeftEdgeAndStaysOnTheScreen() {
        let size = CGSize(width: 320, height: 183)
        XCTAssertEqual(MenuBarIconPlace.windowOrigin(size: size, under: real, on: screens[0].frame), CGPoint(x: 1530, y: 1225))
        let nearEdge = CGRect(x: 2400, y: 1410, width: 29, height: 30)
        XCTAssertEqual(MenuBarIconPlace.windowOrigin(size: size, under: nearEdge, on: screens[0].frame).x, 2240)
    }
}
