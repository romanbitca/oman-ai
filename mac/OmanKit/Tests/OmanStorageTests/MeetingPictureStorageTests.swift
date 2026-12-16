import Foundation
import Testing
@testable import OmanCore
@testable import OmanStorage

@Suite struct MeetingPictureStorageTests {
    private let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3])

    @Test func aPictureKeepsItsFileUntilItIsOldAndItsTextAfter() throws {
        let database = try OmanDatabase.inMemory()
        let meeting = Meeting(title: "Slides", startedAt: Date(timeIntervalSince1970: 0))
        try database.saveMeeting(meeting)
        let old = MeetingPicture(meetingID: meeting.id, at: 10, text: "Agenda", takenAt: Date(timeIntervalSince1970: 100))
        let new = MeetingPicture(meetingID: meeting.id, at: 70, text: "Prices", takenAt: Date(timeIntervalSince1970: 900))
        try database.addPicture(new, jpeg: jpeg)
        try database.addPicture(old, jpeg: jpeg)

        let both = try database.pictures(ofMeeting: meeting.id)
        #expect(both.map(\.text) == ["Agenda", "Prices"], "In the order they were taken")
        let oldFile = try #require(database.pictureFile(both[0]))
        #expect(try Data(contentsOf: oldFile) == jpeg)

        #expect(try database.deletePictureFiles(takenBefore: Date(timeIntervalSince1970: 500)) == 1)
        let after = try database.pictures(ofMeeting: meeting.id)
        #expect(after.map(\.text) == ["Agenda", "Prices"])
        #expect(after[0].fileName == nil)
        #expect(database.pictureFile(after[0]) == nil)
        #expect(!FileManager.default.fileExists(atPath: oldFile.path))
        #expect(database.pictureFile(after[1]) != nil)
    }

    @Test func deletingAMeetingDeletesItsPictures() throws {
        let database = try OmanDatabase.inMemory()
        let meeting = Meeting(title: "Gone", startedAt: Date())
        try database.saveMeeting(meeting)
        let picture = MeetingPicture(meetingID: meeting.id, at: 1, text: "Slide")
        try database.addPicture(picture, jpeg: jpeg)
        let file = try #require(database.pictureFile(try database.pictures(ofMeeting: meeting.id)[0]))

        try database.deleteMeeting(id: meeting.id)
        #expect(try database.pictures(ofMeeting: meeting.id).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func picturesDeletedWithTheirTurnsLoseTheirFilesAndTheirText() throws {
        let database = try OmanDatabase.inMemory()
        let meeting = Meeting(title: "Slides", startedAt: Date())
        let other = Meeting(title: "Another call", startedAt: Date())
        try database.saveMeeting(meeting)
        try database.saveMeeting(other)
        let early = MeetingPicture(meetingID: meeting.id, at: 3, text: "Waiting room")
        let synced = MeetingPicture(meetingID: meeting.id, at: 8, text: "From another Mac")
        let kept = MeetingPicture(meetingID: meeting.id, at: 60, text: "Prices")
        let elsewhere = MeetingPicture(meetingID: other.id, at: 3, text: "Agenda")
        try database.addPicture(early, jpeg: jpeg)
        try database.addPicture(synced, jpeg: nil)
        try database.addPicture(kept, jpeg: jpeg)
        try database.addPicture(elsewhere, jpeg: jpeg)
        let earlyFile = try #require(database.pictureFile(try database.pictures(ofMeeting: meeting.id)[0]))

        try database.deletePictures([early.id, synced.id, elsewhere.id], ofMeeting: meeting.id)
        let left = try database.pictures(ofMeeting: meeting.id)
        #expect(left.map(\.id) == [kept.id])
        #expect(database.pictureFile(left[0]) != nil)
        #expect(!FileManager.default.fileExists(atPath: earlyFile.path))
        #expect(try database.pictures(ofMeeting: other.id).map(\.id) == [elsewhere.id], "Only that meeting's")
        try database.deletePictures([], ofMeeting: meeting.id)
        #expect(try database.pictures(ofMeeting: meeting.id).count == 1)
    }

    @Test func picturesAnotherMacDeletedLoseTheirFilesHere() throws {
        let database = try OmanDatabase.inMemory()
        let meeting = Meeting(title: "Synced", startedAt: Date())
        try database.saveMeeting(meeting)
        let early = MeetingPicture(meetingID: meeting.id, at: 3, text: "Waiting room")
        let kept = MeetingPicture(meetingID: meeting.id, at: 60, text: "Prices")
        try database.addPicture(early, jpeg: jpeg)
        try database.addPicture(kept, jpeg: jpeg)
        let both = try database.pictures(ofMeeting: meeting.id)
        let earlyFile = try #require(database.pictureFile(both[0]))
        let keptFile = try #require(database.pictureFile(both[1]))

        // As when the other Mac deleted the turn the first picture was taken in.
        try database.setPictureTexts([kept], ofMeeting: meeting.id)
        #expect(try database.pictures(ofMeeting: meeting.id).map(\.id) == [kept.id])
        #expect(!FileManager.default.fileExists(atPath: earlyFile.path))
        #expect(FileManager.default.fileExists(atPath: keptFile.path))
    }

    @Test func textFromAnotherMacReplacesTheMeetingsAndKeepsFilesHere() throws {
        let database = try OmanDatabase.inMemory()
        let meeting = Meeting(title: "Synced", startedAt: Date())
        try database.saveMeeting(meeting)
        let here = MeetingPicture(meetingID: meeting.id, at: 5, text: "Draft")
        try database.addPicture(here, jpeg: jpeg)
        var edited = here
        edited.text = "Final"
        let other = MeetingPicture(meetingID: meeting.id, at: 9, text: "Other Mac")

        try database.setPictureTexts([edited, other], ofMeeting: meeting.id)
        let pictures = try database.pictures(ofMeeting: meeting.id)
        #expect(pictures.map(\.text) == ["Final", "Other Mac"])
        #expect(database.pictureFile(pictures[0]) != nil)
        #expect(pictures[1].fileName == nil)
    }
}
