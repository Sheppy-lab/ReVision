import Foundation
import Testing

@testable import ReVisionCore

@MainActor
struct StageTests {
    @Test func theTheaterTakesTheWindowsPlace() async {
        let headset = PretendHeadset()
        await headset.start()
        headset.watchInTheater()
        await headset.pass(seconds: 10)
        #expect(headset.whatIsOpen == ["remote", "theater"] && headset.isPlaying)

        headset.leave()
        for _ in 0..<40 {
            await headset.pass(seconds: 0.1)
            // The window would come up right in front of the remote, which sits low.
            #expect(!headset.whatIsOpen.isSuperset(of: ["main", "remote"]))
        }
        #expect(headset.whatIsOpen == ["main"] && headset.isPlaying)

        headset.watchInTheater()  // again, right away
        await headset.pass(seconds: 10)
        #expect(headset.whatIsOpen == ["remote", "theater"] && headset.isPlaying)
    }

    /// At every moment, however long the windows take, and without any detours.
    @Test(arguments: [0.1, 1.2, 2.5, 5], [0.1, 0.5, 4])
    func theDigitalCrownLeadsBackToThePausedVideo(windowGoes: Double, windowComes: Double) async {
        for moment in stride(from: 0.0, through: 6, by: 0.1) {
            let headset = PretendHeadset(pace: .init(windowComes: windowComes, windowGoes: windowGoes, spaceGoes: windowGoes / 2))
            await headset.start()
            headset.watchInTheater()
            await headset.pass(seconds: 1.1 + moment)  // that's how long the space takes
            headset.pressDigitalCrown()
            await headset.pass(seconds: 2 * (windowComes + windowGoes) + windowGoes / 2 + 0.5)
            #expect(headset.whatIsOpen == ["main"] && !headset.isPlaying && headset.mishaps.isEmpty, "\(moment) s: \(headset)")
        }
    }

    /// It's of no use without the theater. But it can't be closed while it's the only one, so the main window has to come back.
    @Test func theRemoteIsNeverAllThatIsLeft() async {
        let headset = PretendHeadset(pace: .init(spaceGoes: 0.3))
        headset.countsWhatIsGoing = false
        await headset.start()
        headset.watchInTheater()
        await headset.pass(seconds: 1.2)  // the space is there, and the remote is coming
        headset.pressDigitalCrown()
        await headset.pass(seconds: 0.35)
        headset.closeWindow(.main)  // just before the remote is there
        await headset.pass(seconds: 40)
        #expect(headset.whatIsOpen == ["main"] && !headset.isPlaying && headset.problems.isEmpty, "\(headset)")
    }

    /// Once everything has closed, it's too late to ask for a window.
    @Test func theDigitalCrownCanOvertakeTheRemote() async {
        for moment in stride(from: 0.0, through: 2.5, by: 0.1) {
            let headset = PretendHeadset(pace: .init(windowGoes: 2, spaceGoes: 0.3))
            await headset.start()
            headset.watchInTheater()
            await headset.pass(seconds: 10)
            headset.leave()
            await headset.pass(seconds: moment)
            headset.pressDigitalCrown()
            await headset.pass(seconds: 10)
            #expect(headset.whatIsOpen == ["main"] && headset.problems.isEmpty && headset.mishaps.isEmpty, "\(moment) s: \(headset)")
        }
    }

    @Test func changingOnesMindIsFine() async {
        let headset = PretendHeadset(pace: .init(windowComes: 1.7, windowGoes: 1.2, spaceComes: 0.5))
        await headset.start()
        headset.watchInTheater()
        await headset.pass(seconds: 5)
        headset.pressDigitalCrown()
        await headset.pass(seconds: 2.5)
        headset.watchInTheater()  // The remote is still closing, so that one won't do.
        await headset.pass(seconds: 10)
        #expect(headset.whatIsOpen == ["remote", "theater"] && headset.isPlaying, "\(headset)")
    }

    /// The app may still be busy with the first time then: it waits for up to ten seconds until something has closed.
    @Test(arguments: [2.0, 9]) func changingOnesMindTwiceIsFineToo(after seconds: Double) async {
        for moment in stride(from: 0.6, through: 2.6, by: 0.1) {
            let headset = PretendHeadset(pace: .init(windowComes: 0.5, windowGoes: 1, spaceComes: 0.5, spaceGoes: 0.1))
            await headset.start()
            headset.watchInTheater()
            await headset.pass(seconds: 0.9)
            headset.pressDigitalCrown()
            await headset.pass(seconds: seconds)
            headset.watchInTheater()
            await headset.pass(seconds: moment)
            headset.pressDigitalCrown()
            await headset.pass(seconds: 10)
            #expect(headset.whatIsOpen == ["main"] && !headset.isPlaying && headset.problems.isEmpty, "\(moment) s: \(headset)")
        }
    }

    @Test func tappingTheScreenBringsBackOneRemote() async {
        let headset = PretendHeadset()
        await headset.start()
        headset.watchInTheater()
        await headset.pass(seconds: 10)
        headset.closeWindow(.remote)
        await headset.pass(seconds: 2)
        #expect(headset.whatIsOpen == ["theater"] && headset.isPlaying)
        for _ in 0..<5 {
            headset.tapScreen()
            await headset.pass(seconds: 0.05)
        }
        await headset.pass(seconds: 10)
        #expect(headset.whatIsOpen == ["remote", "theater"] && headset.mishaps.isEmpty, "\(headset)")

        // Opening the app from the Home View does the same, rather than leave an empty window in front of the video.
        headset.closeWindow(.remote)
        await headset.pass(seconds: 2)
        headset.openFromHomeView()
        await headset.pass(seconds: 10)
        #expect(headset.whatIsOpen == ["remote", "theater"] && headset.isPlaying && headset.mishaps.isEmpty, "\(headset)")
    }

    @Test(arguments: ["entering", "leaving", "the Digital Crown", "tapping the screen"])
    func aRequestThatVisionOSMissesIsRepeated(when moment: String) async {
        let headset = PretendHeadset()
        await headset.start()
        if moment != "entering" {
            headset.watchInTheater()
            await headset.pass(seconds: 10)
        }
        if moment == "tapping the screen" {
            headset.closeWindow(.remote)
            await headset.pass(seconds: 1)
        }
        headset.missNextRequest()
        switch moment {
        case "entering": headset.watchInTheater()
        case "leaving": headset.leave()
        case "tapping the screen": headset.tapScreen()
        default: headset.pressDigitalCrown()
        }
        await headset.pass(seconds: 10)
        let isTheater = moment == "entering" || moment == "tapping the screen"
        #expect(headset.whatIsOpen == (isTheater ? ["remote", "theater"] : ["main"]), "\(headset)")
        #expect(headset.problems.isEmpty && headset.mishaps.isEmpty, "\(headset)")
    }

    @Test(arguments: [0.5, 2.5], [false, true])
    func leavingBeforeTheTheaterIsThereWorksToo(windowGoes: Double, isTheSpaceComing: Bool) async {
        let headset = PretendHeadset(pace: .init(windowComes: 0.1, windowGoes: windowGoes, spaceComes: 8))
        await headset.start()
        if !isTheSpaceComing { headset.getOutOfSorts() }
        headset.chooseSurroundings()
        await headset.pass(seconds: 0.5)
        headset.watchInTheater()
        await headset.pass(seconds: 1)  // the remote is there already
        headset.leave()
        await headset.pass(seconds: 12)
        #expect(headset.whatIsOpen == ["main"] && headset.isPlaying && headset.problems.isEmpty, "\(headset)")
    }

    /// Whoever picks surroundings in the meantime still gets them, and soon, unless visionOS hasn't heard the request at all.
    @Test(arguments: [false, true], [0.5, 6]) func theSpaceClosesEvenIfVisionOSNeverAnswers(isDeaf: Bool, spaceGoes: Double) async {
        let headset = PretendHeadset(pace: .init(spaceGoes: spaceGoes))
        await headset.start()
        headset.watchInTheater()
        await headset.pass(seconds: 10)
        headset.neglectNextClosing(isDeaf: isDeaf)
        headset.leave()
        await headset.pass(seconds: 2)
        headset.chooseSurroundings()
        await headset.pass(seconds: (isDeaf ? 8 : 3) + spaceGoes)
        #expect(headset.whatIsOpen == ["main", "surroundings"] && headset.isPlaying && headset.spaces == 2, "\(headset)")
        #expect(headset.problems.isEmpty && headset.mishaps.isEmpty, "\(headset)")
    }

    @Test func surroundingsDontComeAfterTheTheater() async {
        let headset = PretendHeadset()
        await headset.start()
        headset.chooseSurroundings()
        await headset.pass(seconds: 5)
        headset.neglectNextClosing(isDeaf: true)
        headset.turnOffSurroundings()
        await headset.pass(seconds: 1)
        headset.chooseSurroundings()
        await headset.pass(seconds: 1)
        headset.watchInTheater()
        await headset.pass(seconds: 1)
        headset.pressDigitalCrown()
        await headset.pass(seconds: 10)
        #expect(headset.whatIsOpen == ["main"] && headset.problems.isEmpty && headset.mishaps.isEmpty, "\(headset)")
    }

    @Test func theTheaterUsesSurroundingsThatAreStillComing() async {
        let headset = PretendHeadset(pace: .init(spaceComes: 3))
        await headset.start()
        headset.chooseSurroundings()
        await headset.pass(seconds: 0.5)
        headset.watchInTheater()
        await headset.pass(seconds: 15)
        #expect(headset.whatIsOpen == ["remote", "theater"] && headset.isPlaying, "\(headset)")
        headset.pressDigitalCrown()
        await headset.pass(seconds: 15)
        #expect(headset.whatIsOpen == ["main"] && !headset.isPlaying, "\(headset)")
    }

    @Test func withoutTheSpaceTheVideoGoesOnInTheWindow() async {
        let headset = PretendHeadset()
        await headset.start()
        headset.getOutOfSorts()
        headset.watchInTheater()
        await headset.pass(seconds: 10)
        #expect(headset.whatIsOpen == ["main"] && headset.isPlaying && headset.stage.space == .closed, "\(headset)")
    }

    @Test(arguments: [0.5, 1.1], [false, true])
    func withoutAWindowEitherThereIsSilence(closesAfter: Double, isPlaying: Bool) async {
        let headset = PretendHeadset()
        await headset.start()
        headset.getOutOfSorts()
        headset.watchInTheater(whilePlaying: isPlaying)
        await headset.pass(seconds: closesAfter)  // a second is what it takes until it's clear that there's no space
        headset.closeWindow(.main)
        await headset.pass(seconds: 10)
        #expect(headset.whatIsOpen.isEmpty && headset.problems.isEmpty && headset.pauses > 0, "\(headset)")
    }

    @Test func aPausedVideoStaysPaused() async {
        let headset = PretendHeadset()
        await headset.start()
        headset.watchInTheater(whilePlaying: false)
        await headset.pass(seconds: 10)
        #expect(headset.whatIsOpen == ["remote", "theater"] && !headset.isPlaying, "\(headset)")
    }

    @Test(arguments: [0.5, 0.9, 5]) func surroundingsCanBeTurnedOffAtAnyTime(after seconds: Double) async {
        let headset = PretendHeadset()  // it takes a second until they're there
        await headset.start()
        headset.chooseSurroundings()
        await headset.pass(seconds: seconds)
        headset.turnOffSurroundings()
        await headset.pass(seconds: 5)
        #expect(headset.whatIsOpen == ["main"] && headset.problems.isEmpty, "\(headset)")

        // The theater isn't surroundings.
        headset.chooseSurroundings()
        await headset.pass(seconds: seconds)
        headset.watchInTheater()
        headset.turnOffSurroundings()
        await headset.pass(seconds: 10)
        #expect(headset.whatIsOpen == ["remote", "theater"] && headset.isPlaying, "\(headset)")
    }

    /// Taking the last ones away can take longer than changing one's mind.
    @Test(arguments: [0.3, 5], [0.2, 0.8, 2.3]) func surroundingsCanComeBackAtAnyTime(offAfter seconds: Double, spaceGoes: Double) async {
        for moment in stride(from: 0.0, through: 4, by: 0.05) {
            let headset = PretendHeadset(pace: .init(spaceComes: 2, spaceGoes: spaceGoes))
            await headset.start()
            headset.chooseSurroundings()
            await headset.pass(seconds: seconds)
            headset.turnOffSurroundings()
            await headset.pass(seconds: moment)
            headset.look(.full)
            headset.chooseSurroundings()
            await headset.pass(seconds: 10)
            #expect(headset.whatIsOpen == ["main", "surroundings"], "\(moment) s: \(headset)")
            #expect(headset.problems.isEmpty && headset.mishaps.isEmpty, "\(moment) s: \(headset)")
            // As long as the first ones are still opening, there's no need to close them.
            if seconds + moment < 2 { #expect(headset.spaces == 1, "\(moment) s: \(headset)") }

            // And off once more, before they're back.
            headset.turnOffSurroundings()
            await headset.pass(seconds: moment)
            headset.chooseSurroundings()
            await headset.pass(seconds: 0.1)
            if headset.turnOffSurroundings() {
                await headset.pass(seconds: 10)
                #expect(headset.whatIsOpen == ["main"] && headset.mishaps.isEmpty, "\(moment) s: \(headset)")
            }
        }
    }

    /// Until they're gone they stay ticked in the menu, so some people turn them off twice.
    @Test(arguments: [0.2, 0.8, 2.3]) func surroundingsCanComeBackAfterTwoAttemptsToTurnThemOff(spaceGoes: Double) async {
        for first in stride(from: 0.05, through: 2, by: 0.15) {
            for second in stride(from: 0.05, through: 2, by: 0.15) {
                let headset = PretendHeadset(pace: .init(spaceGoes: spaceGoes))
                await headset.start()
                headset.chooseSurroundings()
                await headset.pass(seconds: 5)
                headset.turnOffSurroundings()
                await headset.pass(seconds: first)
                headset.turnOffSurroundings()
                await headset.pass(seconds: second)
                headset.chooseSurroundings()
                await headset.pass(seconds: 10)
                #expect(headset.whatIsOpen == ["main", "surroundings"], "\(first) s and \(second) s: \(headset)")
                #expect(headset.problems.isEmpty && headset.mishaps.isEmpty, "\(first) s and \(second) s: \(headset)")
            }
        }
    }

    /// There'd be no way out of them, except for the Digital Crown.
    @Test func surroundingsGoWithTheWindow() async {
        let headset = PretendHeadset(pace: .init(spaceComes: 3))
        await headset.start()
        for moment in [1.0, 2.9, 10] {
            await headset.pass(seconds: 1)
            headset.chooseSurroundings()
            await headset.pass(seconds: moment)
            headset.closeWindow(.main)
            await headset.pass(seconds: 4)
            #expect(headset.whatIsOpen.isEmpty && headset.problems.isEmpty, "\(moment) s: \(headset)")

            // And they can come back with it right away.
            headset.openFromHomeView()
            await headset.pass(seconds: 1)
            headset.chooseSurroundings()
            await headset.pass(seconds: 10)
            #expect(headset.whatIsOpen == ["main", "surroundings"], "\(moment) s: \(headset)")
            headset.pressDigitalCrown()
        }
    }

    /// Even if they have to wait until the last ones or the theater are gone, and the window is back by then.
    @Test(arguments: [true, false]) func surroundingsThatAreStillToComeGoWithTheWindow(afterTheTheater: Bool) async {
        for moment in stride(from: 0.3, through: 3, by: 0.1) {  // earlier, the window isn't quite gone
            let headset = PretendHeadset(pace: .init(spaceGoes: 2))
            await headset.start()
            if afterTheTheater { headset.watchInTheater() } else { headset.chooseSurroundings() }
            await headset.pass(seconds: 10)
            headset.neglectNextClosing(isDeaf: true)
            if afterTheTheater { headset.leave() } else { headset.turnOffSurroundings() }
            await headset.pass(seconds: 2)
            headset.chooseSurroundings()
            await headset.pass(seconds: 0.1)
            headset.closeWindow(.main)
            await headset.pass(seconds: moment)
            headset.openFromHomeView()
            await headset.pass(seconds: 20)
            #expect(headset.whatIsOpen == ["main"] && headset.problems.isEmpty && headset.mishaps.isEmpty, "\(moment) s: \(headset)")
        }
    }

    /// The system's player shows a video that's all around in a space of its own, and visionOS only has room for one.
    @Test(arguments: [0.1, 0.8, 3]) func theTheaterWaitsUntilThePlayersSpaceIsGone(after seconds: Double) async {
        let headset = PretendHeadset(pace: .init(spaceGoes: 2))
        await headset.start()
        headset.look(.progressive)
        headset.watchInWindow()
        await headset.pass(seconds: seconds)
        for _ in 0..<2 {
            headset.watchInTheater()
            await headset.pass(seconds: 15)
            #expect(headset.whatIsOpen == ["remote", "theater"] && headset.isPlaying && headset.problems.isEmpty, "\(headset)")
            headset.leave()
            await headset.pass(seconds: 15)
            #expect(headset.whatIsOpen == ["main", "the player's space"] && headset.isPlaying && headset.problems.isEmpty, "\(headset)")
        }
        // The Digital Crown ends the player's space too, and the app has nothing to do with that.
        let pauses = headset.pauses
        headset.pressDigitalCrown()
        await headset.pass(seconds: 5)
        #expect(headset.whatIsOpen == ["main"] && headset.pauses == pauses && headset.problems.isEmpty && headset.mishaps.isEmpty, "\(headset)")
    }

    @Test func surroundingsMakeWayForThePlayersSpace() async {
        let headset = PretendHeadset()
        await headset.start()
        headset.look(.progressive)
        for _ in 0..<2 {
            headset.chooseSurroundings()
            await headset.pass(seconds: 5)
            #expect(headset.whatIsOpen == ["main", "surroundings"], "\(headset)")
            headset.watchInWindow()
            await headset.pass(seconds: 5)
            #expect(headset.whatIsOpen == ["main", "the player's space"] && headset.stage.space == .closed && headset.isPlaying, "\(headset)")
        }
        headset.watchInTheater()
        await headset.pass(seconds: 15)
        #expect(headset.whatIsOpen == ["remote", "theater"] && headset.isPlaying, "\(headset)")
        #expect(headset.problems.isEmpty && headset.mishaps.isEmpty, "\(headset)")
    }

    @Test(arguments: [0.1, 1, 2, 5]) func aWindowThatSomeoneClosesStaysClosed(after seconds: Double) async {
        let headset = PretendHeadset()
        await headset.start()
        headset.watchInTheater()
        await headset.pass(seconds: 10)
        headset.leave()
        var tries = 0
        while !headset.closeWindow(.main), tries < 100 {
            tries += 1
            await headset.pass(seconds: seconds)
        }
        await headset.pass(seconds: 20)
        #expect(headset.whatIsOpen.isEmpty && !headset.isPlaying, "\(headset)")
    }

    /// The wrong one doesn't always show: a 180° video looks the same in the full style, only the Digital Crown does nothing.
    @Test func everySightHasItsStyle() {
        for surroundings in ViewingSettings.Surroundings.allCases {
            #expect(Stage.Style(surroundings: surroundings, shape: .screen) == (surroundings == .room ? .mixed : .full))
            #expect(Stage.Style(surroundings: surroundings, shape: .dome180) == .progressive)
            #expect(Stage.Style(surroundings: surroundings, shape: .sphere360) == .progressive)
        }
    }

    /// visionOS opens the space in the style that it was told of last, and it isn't told at once.
    @Test(arguments: [Stage.Style.mixed, .full, .progressive], [0.02, 0.3, 2])
    func theSpaceOpensInTheRightStyle(after before: Stage.Style, toldAfter styleTold: Double) async {
        for style in [Stage.Style.mixed, .full, .progressive] {
            let headset = PretendHeadset(pace: .init(styleTold: styleTold))
            await headset.start()
            for wanted in [before, style] {
                headset.look(wanted)
                headset.watchInTheater()
                await headset.pass(seconds: styleTold + 1.5)
                #expect(headset.style == wanted, "\(headset)")
                await headset.pass(seconds: 10)
                #expect(headset.problems.isEmpty && headset.style == wanted, "\(headset)")
                headset.leave()
                await headset.pass(seconds: 10)
            }
            #expect(headset.mishaps.isEmpty, "\(headset)")
        }
    }

    /// visionOS takes in one change at a time, and none while the space is opening.
    @Test(arguments: [0.05, 0.15, 0.5, 1, 1.5, 3], [0.02, 1])
    func theStyleKeepsUpWithTheViewer(changingEvery seconds: Double, toldAfter styleTold: Double) async {
        let headset = PretendHeadset(pace: .init(styleTold: styleTold))
        await headset.start()
        headset.look(.full)
        headset.chooseSurroundings()
        for style in [Stage.Style.mixed, .full, .mixed, .full, .mixed] {
            await headset.pass(seconds: seconds)
            headset.look(style)
        }
        await headset.pass(seconds: 8)
        #expect(headset.style == .mixed && headset.problems.isEmpty, "\(headset)")
        // An ordinary video takes the surroundings as they are, and one that's all around doesn't.
        for style in [Stage.Style.progressive, .full] {
            headset.look(style)
            headset.watchInTheater()
            await headset.pass(seconds: 10)
            #expect(headset.whatIsOpen == ["theater", "remote"] && headset.style == style && headset.problems.isEmpty, "\(headset)")
            headset.leave()
            await headset.pass(seconds: 10)
            headset.chooseSurroundings()
            await headset.pass(seconds: 10)
        }
        #expect(headset.mishaps.isEmpty, "\(headset)")
    }

    /// Someone tries whether a video is meant to be all around, and it isn't.
    @Test(arguments: [Stage.Style.mixed, .full], [0.02, 1])
    func anotherFormatCanBeTakenBack(from style: Stage.Style, toldAfter styleTold: Double) async {
        for moment in stride(from: 0.1, through: 7, by: 0.3) {
            let headset = PretendHeadset(pace: .init(styleTold: styleTold))
            await headset.start()
            headset.look(style)
            headset.watchInTheater()
            await headset.pass(seconds: 10)
            headset.look(.progressive)
            await headset.pass(seconds: moment)
            headset.look(style)
            await headset.pass(seconds: 8)
            #expect(headset.style == style && headset.problems.isEmpty && headset.mishaps.isEmpty, "\(moment) s: \(headset)")
        }
    }

    /// The app has two spaces, and only one can be open. The video goes on meanwhile, and the remote stays.
    @Test(arguments: [Stage.Style.mixed, .full]) func anotherFormatCanTakeAnotherSpace(from style: Stage.Style) async {
        let headset = PretendHeadset()
        await headset.start()
        headset.look(style)
        headset.watchInTheater()
        await headset.pass(seconds: 10)
        for (count, wanted) in [Stage.Style.progressive, style, .progressive].enumerated() {
            headset.look(wanted)
            await headset.pass(seconds: 3)
            #expect(headset.whatIsOpen == ["remote", "theater"] && headset.style == wanted, "\(headset)")
            #expect(headset.spaces == count + 2 && headset.isPlaying && headset.pauses == 0, "\(headset)")
        }
        headset.leave()
        await headset.pass(seconds: 0.1)
        headset.look(style)  // too late, the video is about to go back to the window
        await headset.pass(seconds: 10)
        #expect(headset.whatIsOpen == ["main"] && headset.isPlaying && headset.pauses == 0, "\(headset)")
        #expect(headset.problems.isEmpty && headset.mishaps.isEmpty, "\(headset)")
    }

    /// Surroundings stay for an ordinary video, but one that's all around takes their place, and starts once it's there.
    @Test func surroundingsMakeWayForAVideoThatsAllAround() async {
        let headset = PretendHeadset()
        await headset.start()
        headset.look(.full)
        headset.chooseSurroundings()
        await headset.pass(seconds: 5)
        headset.look(.progressive)
        headset.watchInTheater()
        await headset.pass(seconds: 1.7)
        #expect(!headset.isPlaying, "\(headset)")
        await headset.pass(seconds: 10)
        #expect(headset.whatIsOpen == ["remote", "theater"] && headset.style == .progressive && headset.isPlaying, "\(headset)")
        #expect(headset.problems.isEmpty && headset.mishaps.isEmpty, "\(headset)")
    }

    /// The viewer leaves while the app still waits for the space to make way for the other one, and comes right back.
    @Test func aChangeOfSpacesEndsWithTheVisit() async {
        let headset = PretendHeadset()
        await headset.start()
        headset.watchInTheater()
        await headset.pass(seconds: 10)
        headset.neglectNextClosing(isDeaf: true)
        headset.look(.progressive)
        await headset.pass(seconds: 1)
        headset.neglectNextClosing(isDeaf: true)
        headset.leave()
        await headset.pass(seconds: 2)
        headset.pressDigitalCrown()
        await headset.pass(seconds: 0.6)
        headset.watchInTheater()
        await headset.pass(seconds: 15)
        #expect(headset.whatIsOpen == ["remote", "theater"] && headset.spaces == 2, "\(headset)")
        #expect(headset.problems.isEmpty && headset.mishaps.isEmpty, "\(headset)")
    }

    /// visionOS can refuse to open the other space. The video is back in the window then.
    @Test func theVideoGoesBackToTheWindowWithoutTheOtherSpace() async {
        let headset = PretendHeadset()
        await headset.start()
        headset.watchInTheater()
        await headset.pass(seconds: 10)
        headset.getOutOfSorts()
        headset.look(.progressive)
        await headset.pass(seconds: 10)
        #expect(headset.whatIsOpen.contains("main") && headset.stage.space == .closed && headset.isPlaying && headset.pauses == 0, "\(headset)")
        #expect(headset.problems.isEmpty && headset.mishaps.isEmpty, "\(headset)")
    }

    /// Whatever people do, and however fast: there's always a way on, and the app never asks for two of anything.
    @Test func fiveHundredEveningsEndWell() async {
        for seed in 0..<500 as Range<UInt64> {
            var dice = Dice(seed: seed)
            let headset = PretendHeadset(
                pace: .init(
                    windowComes: .random(in: 0.05...4, using: &dice), windowGoes: .random(in: 0.05...2.5, using: &dice),
                    spaceComes: .random(in: 0.2...4, using: &dice), spaceGoes: .random(in: 0.1...1, using: &dice),
                    styleTold: .random(in: 0.02...2, using: &dice)))
            headset.countsWhatIsGoing = .random(using: &dice)
            headset.losesRequests = .random(using: &dice)
            headset.playerTakesOver = .random(using: &dice)
            await headset.start()
            for _ in 0..<Int.random(in: 1...10, using: &dice) {
                let moves = [
                    { headset.watchInTheater(whilePlaying: headset.isPlaying) }, headset.leave, headset.pressDigitalCrown, headset.tapScreen, headset.chooseSurroundings,
                    headset.turnOffSurroundings, headset.openFromHomeView, headset.getOutOfSorts, headset.missNextRequest,
                    { headset.look(.mixed) }, { headset.look(.full) }, { headset.look(.progressive) }, headset.watchInWindow, headset.goBackToLibrary,
                    { headset.closeWindow(.main) }, { headset.closeWindow(.remote) },
                    { headset.neglectNextClosing(isDeaf: true) }, { headset.neglectNextClosing(isDeaf: false) },
                ]
                for move in moves.shuffled(using: &dice) where move() { break }  // the first one that's possible at the moment
                await headset.pass(seconds: .random(in: 0...1, using: &dice) * .random(in: 0...6, using: &dice))
            }
            await headset.pass(seconds: 60)
            #expect(headset.problems.isEmpty && headset.mishaps.isEmpty, "Evening \(seed): \(headset)")
        }
    }
}

/// Stands in for visionOS, for the app's views, and for whoever wears the headset. It has the habits that visionOS showed in
/// the simulator: everything takes a while, an app's last scene can't be closed, and the Digital Crown doesn't ask.
@MainActor
private final class PretendHeadset: StageActions, @MainActor CustomStringConvertible {
    /// How many seconds everything takes.
    struct Pace {
        var windowComes = 0.5
        var windowGoes = 0.5
        var spaceComes = 1.0
        var spaceGoes = 0.5
        /// Until visionOS hears of another style, every other time. In between it's quick.
        var styleTold = 0.02
    }

    private enum State { case closed, coming, open, going }

    private(set) var stage: Stage!
    private(set) var isPlaying = false
    private(set) var pauses = 0
    /// How many times the space has opened, or tried to.
    private(set) var spaces = 0
    /// What should never happen, not even for a moment.
    private(set) var mishaps: [String] = []
    /// Whether the next space won't open, for reasons of visionOS's own.
    private var isOutOfSorts = false
    /// What visionOS will do with the next request to close the space: forget to answer it, or not even hear it.
    private var isForgetful = false, isDeaf = false
    /// How many requests to close the space the app still waits for an answer to.
    private var unanswered = 0
    /// Whether visionOS will miss the next request for a window, or has. Once an evening is enough.
    private var isInattentive = false, wasInattentive = false
    /// The window that it missed a request for.
    private var missed: Stage.Window?
    /// Whether everything had closed by the time the app asked again. Then only the viewer can open it.
    private var isHelpless = false
    /// Whether a scene that's about to go still counts when visionOS makes sure that it isn't closing the last one.
    var countsWhatIsGoing = true
    /// Whether an app with nothing open asks for a window in vain. It's often asleep before it gets to ask.
    var losesRequests = true
    /// Whether the system's player takes the surroundings away to show a video all around, or leaves both as they are.
    var playerTakesOver = true

    private let clock = PretendClock()
    private let pace: Pace
    private var windows: [String: (kind: Stage.Window, state: State)] = [:]
    private var space = State.closed
    /// The space of the system's player, which it has for a video that's all around, and how many there have been.
    private var playerSpace = State.closed, playerSpaces = 0
    /// Whether the main window has a video rather than the library.
    private var hasVideo = false
    /// The style that goes with the surroundings that the viewer has picked, and with the video.
    private var surroundings = Stage.Style.mixed, isVideoAllAround = false
    /// The style that visionOS knows of for the space that everything shares but videos that are all around, and when it has last
    /// taken in a new one.
    private var knownStyle = Stage.Style.mixed, lastChangeOfStyle = Duration.zero
    /// Whether the space is the one for videos that are all around. That one's always progressive.
    private var isSpaceAllAround = false
    /// Whether it took visionOS a while to hear of the last style, as it does while the app is busy.
    private var wasBusy = false
    /// The style that the space is really in. None at all, and everything's black, if visionOS got into a muddle.
    private(set) var style: Stage.Style?
    /// What the viewer has closed, unless it has come back since. Without any of that there has to be a window.
    private var closedByViewer: Set<Stage.Window> = []
    /// What the last thing that the viewer did should lead to, unless either would do.
    private var wish: Stage.Space? = .closed
    /// Whether it's the Digital Crown or the system's player that has closed the space, or is about to.
    private var isTakenAway = false
    /// The window that the viewer has just asked for. Until it's there the app doesn't know, and may open one as well.
    private var surprise: String?
    /// Whether the space's view is there. It is before the space has quite opened.
    private var hasSpaceView = false
    /// What the views have reacted to already.
    private var noticed: Set<String> = []
    private var story: [String] = []

    init(pace: Pace = Pace()) {
        self.pace = pace
        stage = Stage(
            play: { [unowned self] in isPlaying = true }, pause: { [unowned self] in (isPlaying, pauses) = (false, pauses + 1) },
            suitableStyle: { [unowned self] in $0 == .theater && isVideoAllAround ? .progressive : surroundings },
            start: { [clock] in clock.start($0) }, sleep: { [clock] in await clock.sleep(for: $0) })
        clock.whenAllAreAsleep = { [unowned self] in updateViews() }
    }

    func start() async {
        bring(.main)
        await pass(seconds: 10)
        story = []
    }

    func pass(seconds: Double) async { await clock.pass(.seconds(seconds)) }

    // MARK: How it ended

    var whatIsOpen: Set<String> {
        var all = Set(windows.values.map(\.kind.rawValue))
        if space != .closed { all.insert(stage.space == .theater ? "theater" : "surroundings") }
        if playerSpace != .closed { all.insert("the player's space") }
        return all
    }

    /// What's wrong with how things are now that everything has settled.
    var problems: [String] {
        let isTheater = stage.space == .theater
        var problems: [String] = []
        if windows.isEmpty, closedByViewer.isEmpty, !isHelpless { problems.append("no window") }
        if windows.values.contains(where: { $0.kind == (isTheater ? .main : .remote) }) { problems.append("the wrong window") }
        if windows.isEmpty, !isTheater, isPlaying { problems.append("sound from nowhere") }
        if windows.isEmpty, !isTheater, space != .closed { problems.append("stranded in the surroundings") }
        if (space == .open) != (stage.space != .closed) { problems.append("the space is \(space)") }
        // It's the remote that sees to the right space. If the viewer has closed that, it does once it's back.
        if space == .open, style != stage.wantedStyle, !stage.needsOtherSpace || hasOpen(.remote) {
            problems.append("the space is \(style.map { "\($0)" } ?? "black")")
        }
        if stage.isLeaving { problems.append("still leaving") }
        if let wish, wish != stage.space { problems.append("the viewer wanted it to be \(wish)") }
        return problems
    }

    var description: String {
        "\(whatIsOpen.sorted()), \(stage.space), playing: \(isPlaying), \(problems + mishaps), after \(story.joined(separator: ", "))"
    }

    private func tell(_ event: String) {
        story.append("\(event) at \(clock.now)")
    }

    // MARK: What the viewer does, if it's possible at the moment

    @discardableResult func watchInTheater(whilePlaying isPlaying: Bool = true) -> Bool {
        guard hasOpen(.main), stage.space != .theater else { return false }
        tell("theater")
        hasVideo = true
        // While surroundings are still closing, it's too soon for a video that would have used them, and that stays in the window.
        wish = space == .going && !isVideoAllAround ? .closed : .theater
        stage.askForTheater(whilePlaying: isPlaying)
        self.isPlaying = false  // the system's player pauses when it loses the video
        guard let request = stage.takeRequest() else {
            mishaps.append("no request")
            return true
        }
        clock.start { [self] in await stage.enterTheater(request, with: self) }
        return true
    }

    /// Opens a video in the main window, where the system's player has it.
    @discardableResult func watchInWindow() -> Bool {
        guard hasOpen(.main), stage.space != .theater, !hasVideo else { return false }
        tell("video")
        (hasVideo, isPlaying) = (true, true)
        return true
    }

    @discardableResult func goBackToLibrary() -> Bool {
        guard hasOpen(.main), stage.space != .theater, hasVideo else { return false }
        tell("library")
        (hasVideo, isPlaying) = (false, false)
        return true
    }

    @discardableResult func leave() -> Bool {
        guard hasOpen(.remote), !stage.isLeaving, stage.space == .theater else { return false }
        tell("leave")
        wish = .closed
        stage.askToLeave()
        return true
    }

    @discardableResult func tapScreen() -> Bool {
        guard space == .open, stage.space == .theater, !stage.needsOtherSpace else { return false }
        tell("tap")
        if stage.hasRemote { isPlaying.toggle() } else { clock.start { [self] in await stage.openRemote(with: self) } }
        return true
    }

    @discardableResult func pressDigitalCrown() -> Bool {
        if playerSpace == .open {
            tell("Digital Crown in the player's space")
            clock.start { [self] in await letPlayerSpaceGo() }
            return true
        }
        guard space == .open else { return false }
        tell("Digital Crown")
        // If the app has asked for that too, it can't tell who it was. Then what was to come next still does: surroundings that
        // have been picked since, or the other space.
        let isAmbiguous = unanswered > 0 && wish == .backdrop || stage.needsOtherSpace || stage.isChangingSpace
        (wish, isTakenAway) = (isAmbiguous ? nil : .closed, true)
        clock.start { [self] in await letSpaceGo() }
        return true
    }

    @discardableResult func chooseSurroundings() -> Bool {
        guard hasOpen(.main), stage.space != .theater || stage.isLeaving else { return false }
        tell("surroundings")
        hasVideo = false  // only the library offers them
        wish = isTakenAway && space == .going ? nil : .backdrop  // the app may not know of that yet
        clock.start { [self] in await stage.openBackdrop(with: self) }
        return true
    }

    /// Picks surroundings or a video that go with this style.
    @discardableResult func look(_ style: Stage.Style) -> Bool {
        let isNew = style == .progressive ? !isVideoAllAround : isVideoAllAround || surroundings != style
        guard isNew, !windows.isEmpty else { return false }
        tell("\(style)")
        isVideoAllAround = style == .progressive
        if !isVideoAllAround { surroundings = style }
        // If that's the last thing before the Digital Crown closes the theater, the app takes it for the change that it needs.
        if space == .going, stage.space == .theater, stage.needsOtherSpace, wish == .closed { wish = nil }
        return true
    }

    @discardableResult func turnOffSurroundings() -> Bool {
        guard hasOpen(.main), stage.space == .backdrop else { return false }
        tell("no surroundings")
        hasVideo = false
        wish = .closed
        clock.start { [self] in await stage.closeBackdrop(with: self) }
        return true
    }

    @discardableResult func openFromHomeView() -> Bool {
        guard windows.isEmpty else { return false }  // otherwise it only brings those to the front
        tell("opened from the Home View")
        if stage.space == .backdrop { wish = nil }  // just in time or not
        surprise = bring(.main)
        return true
    }

    @discardableResult func closeWindow(_ kind: Stage.Window) -> Bool {
        guard let name = windows.first(where: { $0.value == (kind, .open) })?.key else { return false }
        tell("closed the \(kind)")
        if kind == .main, stage.space == .backdrop || wish == .backdrop { wish = windows.count == 1 ? .closed : nil }
        closedByViewer.insert(kind)
        windows[name]?.state = .going
        after(0.2) { self.gone(name) }
        return true
    }

    @discardableResult func getOutOfSorts() -> Bool {
        guard !isOutOfSorts else { return false }
        isOutOfSorts = true
        return true
    }

    @discardableResult func missNextRequest() -> Bool {
        guard !wasInattentive else { return false }
        (isInattentive, wasInattentive) = (true, true)
        return true
    }

    @discardableResult func neglectNextClosing(isDeaf: Bool) -> Bool {
        guard !self.isDeaf, !isForgetful else { return false }
        if isDeaf { self.isDeaf = true } else { isForgetful = true }
        return true
    }

    // MARK: What visionOS does

    func open(_ kind: Stage.Window) {
        if !isNeeded(kind) { mishaps.append("asked for the \(kind) for nothing at \(clock.now)") }
        // The app puts it above the remote if there's one, and that has to stay for it.
        if kind == .main, stage.hasRemote, !hasOpen(.remote), !closedByViewer.contains(.remote) {
            mishaps.append("put the \(kind) above a remote that's about to go at \(clock.now)")
        }
        let isAnythingOpen = space == .open || space == .going || windows.values.contains { $0.state == .open || $0.state == .going }
        guard !isInattentive, isAnythingOpen || !losesRequests else {
            tell("asked for the \(kind) in vain")
            if isInattentive { missed = kind } else if missed == kind { isHelpless = true }
            isInattentive = false
            return
        }
        bring(kind)
    }

    private func isNeeded(_ kind: Stage.Window) -> Bool { (stage.space == .theater && !stage.isLeaving) == (kind == .remote) }

    @discardableResult
    private func bring(_ kind: Stage.Window) -> String {
        let name = UUID().uuidString
        windows[name] = (kind, .coming)
        if windows.contains(where: { $0.key != name && $0.key != surprise && $0.value.kind == kind && $0.value.state != .going }) {
            mishaps.append("a second \(kind) at \(clock.now)")
        }
        after(pace.windowComes) { [self] in
            windows[name]?.state = .open
            if name == surprise { surprise = nil }
            closedByViewer.remove(kind)
            (missed, isHelpless) = (nil, false)
            stage.opened(kind, name: name)
            if kind == .main { clock.start { [self] in await stage.handOverToRemote(with: self) } }  // what its view does first
        }
        return name
    }

    func close(_ kind: Stage.Window) {
        if isNeeded(kind) { mishaps.append("closed the \(kind) although it's needed at \(clock.now)") }
        if kind == .main, !windows.values.contains(where: { $0.kind == .remote && $0.state != .coming }), closedByViewer.isEmpty {
            mishaps.append("closed the main window without the remote at \(clock.now)")
        }
        for (name, window) in windows where window == (kind, .open) {
            let others = windows.filter { $0.key != name && ($0.value.state == .open || $0.value.state == .going && countsWhatIsGoing) }
            guard !others.isEmpty || space == .open || space == .going && countsWhatIsGoing else { return }
            windows[name]?.state = .going
            after(pace.windowGoes) { self.gone(name) }
        }
    }

    func openSpace(_ style: Stage.Style) async -> Bool {
        guard space == .closed, playerSpace == .closed else { return false }
        isSpaceAllAround = style == .progressive
        (space, self.style, lastChangeOfStyle, isTakenAway) = (.coming, isSpaceAllAround ? style : knownStyle, clock.now, false)
        spaces += 1
        await clock.sleep(for: .seconds(pace.spaceComes * 0.8))
        guard !isOutOfSorts else {
            (space, isOutOfSorts, wish) = (.closed, false, nil)  // another request may be waiting for its turn
            return false
        }
        hasSpaceView = true
        stage.openedSpace(name: "space \(spaces)")
        await clock.sleep(for: .seconds(pace.spaceComes * 0.2))
        space = .open
        await clock.sleep(for: .seconds(0.05))
        return true
    }

    func closeSpace() async {
        guard space == .open else { return }
        let (wasDeaf, wasForgetful) = (isDeaf, isForgetful)
        (isDeaf, isForgetful) = (false, false)
        if !wasDeaf { await letSpaceGo() }
        guard wasDeaf || wasForgetful else { return }
        unanswered += 1
        await clock.sleep(for: .seconds(50))
        unanswered -= 1
    }

    private func letSpaceGo() async {
        space = .going
        await clock.sleep(for: .seconds(pace.spaceGoes))
        (space, hasSpaceView) = (.closed, false)
        stage.closedSpace(name: "space \(spaces)")
    }

    /// The system's player shows a video all around by itself.
    private func openPlayerSpace() async {
        if wish == .backdrop { wish = nil }  // there's no need for surroundings any more
        if space == .open, playerTakesOver {
            isTakenAway = true
            await letSpaceGo()
        }
        guard space == .closed, playerSpace == .closed else { return }
        playerSpace = .coming
        playerSpaces += 1
        stage.openedSpace(name: "the player's \(playerSpaces)")
        await clock.sleep(for: .seconds(pace.spaceComes))
        playerSpace = .open
        if !hasVideoAllAroundInWindow { await letPlayerSpaceGo() }
    }

    private func letPlayerSpaceGo() async {
        guard playerSpace == .open else { return }
        playerSpace = .going
        await clock.sleep(for: .seconds(pace.spaceGoes))
        playerSpace = .closed
        stage.closedSpace(name: "the player's \(playerSpaces)")
    }

    private var hasVideoAllAroundInWindow: Bool { hasVideo && isVideoAllAround && hasOpen(.main) && stage.space != .theater }

    /// visionOS hears of another style. It isn't listening while the space opens, and two at once are too much for it.
    private func hear(of told: Stage.Style) {
        let new = told == .full ? told : .mixed
        guard new != knownStyle else { return }
        knownStyle = new
        guard space != .closed, !isSpaceAllAround else { return }
        if space == .coming { mishaps.append("changed the style of a space that's opening at \(clock.now)") }
        let isTooSoon = clock.now < lastChangeOfStyle + .seconds(1.5)
        if isTooSoon { mishaps.append("changed the style twice at \(clock.now)") }
        if space == .open { (style, lastChangeOfStyle) = (isTooSoon ? nil : new, clock.now) }
    }

    private func gone(_ name: String) {
        windows[name] = nil
        stage.closedWindow(name: name)
    }

    // MARK: What the app's views do

    private func updateViews() {
        when(hasVideoAllAroundInWindow, "all around") { [self] in await openPlayerSpace() }
        when(!hasVideoAllAroundInWindow, "not all around") { [self] in await letPlayerSpaceGo() }
        for (name, window) in windows where window.kind == .remote {
            when(window.state == .open && stage.space != .theater, "\(name) is left behind") { [self] in await stage.handOverToMain(with: self) }
        }
        when(hasOpen(.remote) && stage.needsOtherSpace, "needs the other space") { [self] in await stage.changeSpace(with: self) }
        // The space's view hides the video until then.
        when(hasSpaceView && isSpaceAllAround != (stage.wantedStyle == .progressive) && !stage.needsOtherSpace, "in the wrong space") { [self] in
            mishaps.append("showed the video in the wrong space at \(clock.now)")
        }
        when(hasSpaceView && stage.isLeaving, "leaving") { [self] in await stage.leaveTheater(with: self) }
        for style in [Stage.Style.mixed, .full, .progressive] {
            when(hasSpaceView && stage.wantedStyle == style, "wants \(style)") { [self] in stage.updateStyle() }
            when(stage.style == style, "tells \(style)") { [self] in
                if style != knownStyle { wasBusy.toggle() }
                await clock.sleep(for: .seconds(wasBusy ? pace.styleTold : 0.02))
                hear(of: stage.tellStyle())
            }
        }
        for hasWindows in [true, false] {
            when(hasSpaceView && stage.hasWindows == hasWindows, "windows: \(hasWindows)") { [self] in await stage.closeDesertedBackdrop(with: self) }
        }
    }

    /// Does something once when something has become true, like `onChange(of:initial:)`.
    private func when(_ isTrue: Bool, _ what: String, _ work: @escaping @MainActor () async -> Void) {
        if !isTrue { noticed.remove(what) } else if noticed.insert(what).inserted { clock.start(work) }
    }

    private func hasOpen(_ kind: Stage.Window) -> Bool { windows.values.contains { $0 == (kind, .open) } }

    private func after(_ seconds: Double, _ action: @escaping () -> Void) {
        clock.start { [clock] in
            await clock.sleep(for: .seconds(seconds))
            action()
        }
    }
}

/// Time that only passes while everyone's asleep, so that a whole evening takes no more than a moment.
@MainActor
private final class PretendClock {
    private(set) var now = Duration.zero
    /// Gets a chance to start something before time goes on.
    var whenAllAreAsleep = {}
    private var awake = 0
    private var sleepers: [(end: Duration, wake: CheckedContinuation<Void, Never>)] = []

    func start(_ work: @escaping @MainActor () async -> Void) {
        awake += 1
        Task {
            await work()
            awake -= 1
        }
    }

    /// Only for work that this clock has started.
    func sleep(for duration: Duration) async {
        awake -= 1
        await withCheckedContinuation { sleepers.append((now + duration, $0)) }
    }

    func pass(_ duration: Duration) async {
        let end = now + duration
        while true {
            repeat {
                while awake > 0 { await Task.yield() }
                whenAllAreAsleep()
            } while awake > 0
            guard let next = sleepers.indices.min(by: { sleepers[$0].end < sleepers[$1].end }), sleepers[next].end <= end else { break }
            let sleeper = sleepers.remove(at: next)
            now = sleeper.end
            awake += 1
            sleeper.wake.resume()
        }
        now = end
    }
}

/// The same numbers every time, so that an evening that went wrong can be watched again.
private struct Dice: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var bits = state
        bits = (bits ^ (bits >> 30)) &* 0xBF58_476D_1CE4_E5B9
        bits = (bits ^ (bits >> 27)) &* 0x94D0_49BB_1331_11EB
        return bits ^ (bits >> 31)
    }
}
