import OmanCore

// Chrome and the other Chromium browsers start this helper for OmanAI's extension, through the manifest OmanAI writes
// in their NativeMessagingHosts folders. It only keeps who Google Meet showed speaking, beside OmanAI's database.
MeetHost(log: .standard).run()
