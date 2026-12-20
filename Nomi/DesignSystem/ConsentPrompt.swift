import SwiftUI

/// Die Frage vor dem ersten Einsatz von Claude bzw. ElevenLabs (Entwurf B in `design/consent/zustimmung.png`).
/// Zeigt die App als Blatt, die Teilen-Erweiterung direkt in ihrer Ansicht.
struct ConsentPrompt: View {
    let kind: AIConsent.Kind
    let answer: (Bool) -> Void

    static let privacyURL = URL(string: "https://nomi.oneinchapps.com/datenschutz.html")!

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(kind == .claude ? "NOMI FRAGT KURZ" : "NOMIS STIMME")
                        .font(.meta)
                        .tracking(1.6)
                        .foregroundStyle(Color.brand)
                    Text(kind == .claude ? "Darf nomi dafür KI nutzen?" : "Soll nomi mit eigener Stimme sprechen?")
                        .font(.cardTitle)
                        .foregroundStyle(Color.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                ChefiView(spoonTilt: -0.5, spoonLift: 2, winks: kind == .claude)
                    .frame(width: 58, height: 66)
                    .accessibilityHidden(true)
            }

            if kind == .claude {
                VStack(alignment: .leading, spacing: 14) {
                    fact(
                        color: .brand,
                        title: "An Claude von Anthropic (USA)",
                        text: "Für Antworten, Vorschläge und den Import gehen deine Nachricht, eure Rezepte, Plan, Einkaufsliste und eure Vornamen dorthin."
                    )
                    fact(
                        color: .sage,
                        title: "Nicht fürs Training",
                        text: "Anthropic nutzt es nicht für seine Modelle. Ohne KI gehen Liste, Plan, Rezepte und Timer ganz normal."
                    )
                }
            } else {
                Text("Dafür geht der Text von nomis Antwort an ElevenLabs (USA), deine eigene Stimme nie. Sonst liest dein \(Self.deviceName) vor.")
                    .font(.bodySans)
                    .foregroundStyle(Color.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 10) {
                Button(kind == .claude ? "Einverstanden" : "Ja, mit nomis Stimme") { answer(true) }
                    .buttonStyle(PrimaryButtonStyle(showsArrow: false))
                    .accessibilityIdentifier("consent-accept")
                Button(kind == .claude ? "Lieber nicht" : "\(Self.deviceName)-Stimme") { answer(false) }
                    .buttonStyle(.secondary)
                    .accessibilityIdentifier("consent-decline")
                Link("Was genau gesendet wird", destination: Self.privacyURL)
                    .font(.captionSans)
                    .foregroundStyle(Color.brand)
                    .padding(.top, 2)
            }
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.top, 28)
        .padding(.bottom, 12)
        .frame(maxWidth: Metrics.readableWidth)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("consent-sheet")
    }

    private func fact(color: Color, title: String, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle().fill(color).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.bodySansMedium).foregroundStyle(Color.ink)
                Text(text)
                    .font(.captionSans)
                    .foregroundStyle(Color.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    static var deviceName: String {
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
    }
}
