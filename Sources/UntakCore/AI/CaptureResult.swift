import Foundation
import FoundationModels

@Generable
public enum ActionKind: String, Sendable {
    case create, update, complete, drop, block, unblock, addEntry
}

@Generable
public enum StatusChoice: String, Sendable { case unchanged, captured, actionable, committed, waiting, someday }

@Generable
public enum KindChoice: String, Sendable { case unchanged, task, investigation, idea, decision, context }

@Generable
public enum PriorityChoice: String, Sendable { case unchanged, urgent, high, normal, low }

@Generable
public struct CaptureAction: Sendable {
    @Guide(description: "What to do with the item.")
    public var action: ActionKind
    @Guide(description: "Title of the existing item this refers to (copy exactly from the candidate list), or a short new title for create.")
    public var title: String
    @Guide(description: "captured = worth remembering, actionable = probably need to do, committed = decided to do, waiting = depends on someone, someday = maybe later.")
    public var status: StatusChoice
    public var kind: KindChoice
    @Guide(description: "Only set when the user implies importance or urgency.")
    public var priority: PriorityChoice
    @Guide(description: "Name of the person being waited on, e.g. Brian. Empty string if not waiting.")
    public var waitingOn: String
    @Guide(description: "Due date as yyyy-MM-dd if the user gave one, else empty.")
    public var due: String
    @Guide(description: "Short project name only if the user named one (e.g. SU8). Empty string otherwise.")
    public var project: String
    @Guide(description: "For addEntry/block: the note text (a discovery, attempt, question, decision or reason).")
    public var note: String
    @Guide(description: "Set true if the user says this project is now THE current priority/focus.")
    public var makeFocus: Bool
}

@Generable
public struct CaptureResult: Sendable {
    @Guide(description: "Actions implied by the message. Usually one. Do not turn thoughts into tasks.")
    public var actions: [CaptureAction]
    @Guide(description: "One short natural confirmation sentence, e.g. Got it, SU8 is now your top priority. Never mention action names like create or update.")
    public var reply: String
}
