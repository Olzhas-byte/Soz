import Foundation

/// Sends the text of a recording to the Soz server (`server/`), where Claude picks out the tasks.
/// Only the text goes out: no sound, no name, no identifier of the phone.
enum TaskServer {
    enum Problem: Error, Equatable {
        /// These three pass by themselves: the recording waits and is sent again later.
        case offline
        case tooMany
        case unavailable
        /// This very text gave no usable answer.
        case unreadable

        var text: String {
            switch self {
            case .offline: return String(localized: "Finding tasks needs the internet. Soz will continue when it is back.")
            case .tooMany: return String(localized: "Too many requests for now. Try again later.")
            case .unavailable, .unreadable: return String(localized: "The server did not answer. Try again later.")
            }
        }
    }

    private static let url = URL(string: "https://soz-server-production.up.railway.app/v1/tasks")!
    private static let session: URLSession = {
        // Nothing of the text is left in a cache on the disk.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 40
        return URLSession(configuration: configuration)
    }()

    /// `date` is when the note was spoken: "tomorrow" counts from then.
    static func find(in note: String, spokenAt date: Date) async throws -> [TaskDraft] {
        var found: [TaskDraft] = []
        var unreadable: Error?
        for part in TaskRules.parts(of: note) {
            do {
                for draft in try TaskRules.drafts(from: await answer(to: part), now: date) where !found.contains(draft) {
                    found.append(draft)
                }
            } catch let problem as Problem where problem != .unreadable {
                throw problem
            } catch {
                // One bad answer must not cost the tasks from the rest of the note.
                unreadable = error
            }
        }
        if found.isEmpty, let unreadable { throw unreadable }
        return found
    }

    private static func answer(to note: String) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["note": note])
        do {
            let (data, response) = try await session.data(for: request)
            switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
            case 200: return data
            case 429: throw Problem.tooMany
            case 400, 413, 422: throw Problem.unreadable
            default: throw Problem.unavailable
            }
        } catch let error as URLError {
            throw Connection.isOnline && error.code != .notConnectedToInternet ? Problem.unavailable : Problem.offline
        }
    }
}
