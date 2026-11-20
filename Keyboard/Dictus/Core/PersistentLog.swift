// Stand-in for Dictus's PersistentLog and LogEvent, which write a diagnostic
// file the app exports. Stick doesn't keep that file: the calls the copied
// keyboard code makes compile and do nothing.
import Foundation

enum LogEvent {
    case diagnosticProbe(component: String, instanceID: String, action: String, details: String)
    case keyRepeatStarted
    case keyRepeatStopped(ticks: Int, reason: String)
    case userDictionaryReset(clearedCount: Int)
    case userDictionaryWordLearned(learnedCount: Int)
    case userDictionaryStaleDiscarded(removed: Int, learnedCount: Int, days: Int)
    case userDictionaryPruned(removed: Int, learnedCount: Int)
    case userDictionaryMigrated(stamped: Int, droppedStamps: Int, learnedCount: Int)
    case userDictionaryEvicted(removed: Int, learnedCount: Int, cap: Int)
}

enum PersistentLog {
    static func log(_ event: LogEvent) {}
}
