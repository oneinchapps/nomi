import Foundation
import Observation
import Supabase

/// Zustimmung pro Person, bevor Daten an Claude (Anthropic) oder ElevenLabs gehen (Apple 5.1.2).
/// Gespeichert in `ai_consents` – gilt damit auf allen Geräten; die Functions prüfen dieselbe Zeile.
/// Gefragt wird beim ersten Mal, genau dort, wo es gebraucht wird (`ask` zeigt das Blatt).
@Observable
final class AIConsent {
    static let shared = AIConsent()

    enum Kind: String, Sendable {
        case claude
        case voice
    }

    /// nil = noch nicht gefragt
    private(set) var claude: Bool?
    private(set) var voice: Bool?
    private(set) var isLoaded = false

    /// Zeigt die Frage an; die App setzt es beim Start, die Teilen-Erweiterung in ihrer Ansicht
    @ObservationIgnored var ask: ((Kind) async -> Bool)?

    @ObservationIgnored private var loadedFor: UUID?
    /// Zwei Aufrufe gleichzeitig (z. B. Vorschläge und Chat) sollen nur ein Blatt zeigen
    @ObservationIgnored private var asking: [Kind: Task<Bool, Never>] = [:]

    struct Declined: LocalizedError {
        var errorDescription: String? {
            "Ohne dein Okay fragt nomi die KI nicht. Du kannst es jederzeit im Profil unter „KI und Stimme“ ändern."
        }
    }

    func value(_ kind: Kind) -> Bool? {
        switch kind {
        case .claude: claude
        case .voice: voice
        }
    }

    /// Lädt die eigene Zeile, einmal pro angemeldeter Person
    @discardableResult
    func load(force: Bool = false) async -> Bool {
        guard let userId = supabase.auth.currentUser?.id else { return false }
        if !force, loadedFor == userId { return true }
        struct Row: Decodable {
            let claude: Bool?
            let voice: Bool?
        }
        do {
            let rows: [Row] = try await supabase.from("ai_consents")
                .select("claude, voice")
                .eq("user_id", value: userId)
                .limit(1)
                .execute()
                .value
            claude = rows.first?.claude
            voice = rows.first?.voice
            loadedFor = userId
            isLoaded = true
            return true
        } catch {
            return false
        }
    }

    /// Speichert eine Wahl (auch aus den Schaltern im Profil)
    func set(_ kind: Kind, _ granted: Bool) async throws {
        guard let userId = supabase.auth.currentUser?.id else { return }
        let before = value(kind)
        apply(kind, granted)
        // Nur die eine Spalte schicken – beim Upsert bleibt die andere, wie sie war
        struct Row: Encodable {
            let userId: UUID
            let kind: Kind
            let granted: Bool

            enum Keys: String, CodingKey { case user_id, claude, voice, updated_at }

            func encode(to encoder: Encoder) throws {
                var container = encoder.container(keyedBy: Keys.self)
                try container.encode(userId, forKey: .user_id)
                try container.encode(granted, forKey: kind == .claude ? .claude : .voice)
                try container.encode(ISO8601DateFormatter().string(from: .now), forKey: .updated_at)
            }
        }
        do {
            try await supabase.from("ai_consents")
                .upsert(Row(userId: userId, kind: kind, granted: granted), onConflict: "user_id")
                .execute()
        } catch {
            apply(kind, before)
            throw error
        }
    }

    /// true, wenn die Person zugestimmt hat – fragt beim ersten Mal nach.
    /// Ein „Nein“ zur KI fragt beim nächsten Mal wieder (sonst wäre der Chat stumm, ohne dass man weiß, warum);
    /// ein „Nein“ zur Stimme bleibt, dann liest das Gerät vor.
    func ensure(_ kind: Kind) async -> Bool {
        guard await load() else {
            // Ohne Verbindung entscheidet die Function (428); die Stimme fällt aufs Gerät zurück
            return kind == .claude
        }
        if value(kind) == true { return true }
        if kind == .voice, value(kind) == false { return false }
        if let running = asking[kind] { return await running.value }
        let task = Task { await self.askAndStore(kind) }
        asking[kind] = task
        let granted = await task.value
        asking[kind] = nil
        return granted
    }

    /// Wie `ensure`, wirft aber bei „Lieber nicht“ – für Aufrufe, die ohne Zustimmung nicht laufen
    func require(_ kind: Kind) async throws {
        guard await ensure(kind) else { throw Declined() }
    }

    /// Die Function sagt „keine Zustimmung“ (428), obwohl die App anderes dachte – beim nächsten Mal neu fragen
    func invalidate(_ kind: Kind) {
        apply(kind, nil)
    }

    private func askAndStore(_ kind: Kind) async -> Bool {
        let granted: Bool
        if Self.autoConsent {
            granted = true
        } else if let ask {
            granted = await ask(kind)
        } else {
            return false
        }
        // Speichern klappt nicht? Dann meldet sich die Function mit 428, und es wird neu gefragt
        try? await set(kind, granted)
        return granted
    }

    private func apply(_ kind: Kind, _ value: Bool?) {
        switch kind {
        case .claude: claude = value
        case .voice: voice = value
        }
    }

    /// UI-Tests stimmen still zu – geschrieben wird trotzdem, damit die Functions es sehen
    private static var autoConsent: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["NOMI_AUTO_CONSENT"] == "1"
        #else
        false
        #endif
    }
}
