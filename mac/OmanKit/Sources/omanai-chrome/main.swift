import Foundation
import OmanCore

// Chrome and the other Chromium browsers start this helper for OmanAI's extension, through the manifest OmanAI writes
// in their NativeMessagingHosts folders. It only keeps who Google Meet showed speaking, beside OmanAI's database.
// It ends once its own file was replaced or deleted, so an updated OmanAI's helper takes over.
let path = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL.path
let started = FileStamp.of(path)
MeetHost(log: .standard).run(isCurrent: { FileStamp.of(path) == started })
