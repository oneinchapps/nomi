// Zustimmung vor KI-Diensten (Tabelle ai_consents): Die App fragt, bevor sie etwas schickt.
// Die Functions prüfen hier zusätzlich, damit niemand an der App vorbei Daten an Claude oder ElevenLabs gibt.
// Fehlt sie, antwortet die Function mit 428 und { consent: "claude" | "voice" } – die App fragt dann nach.

export type ConsentKind = "claude" | "voice";

export class ConsentMissing extends Error {
  constructor(readonly kind: ConsentKind) {
    super(`consent missing: ${kind}`);
  }
}

// deno-lint-ignore no-explicit-any
type Client = any;

/** Reine Entscheidung, damit testbar: nur ein ausdrückliches Ja zählt */
export function granted(row: { claude?: boolean | null; voice?: boolean | null } | null, kind: ConsentKind): boolean {
  return row?.[kind] === true;
}

/** Wirft ConsentMissing, wenn die Person (noch) nicht zugestimmt hat. `admin` = service_role-Client. */
export async function ensureConsent(admin: Client, userId: string, kind: ConsentKind): Promise<void> {
  const { data, error } = await admin.from("ai_consents").select("claude, voice").eq("user_id", userId).maybeSingle();
  if (error) throw error;
  if (!granted(data, kind)) throw new ConsentMissing(kind);
}

export function consentResponse(e: ConsentMissing): Response {
  const message = e.kind === "claude"
    ? "Dafür braucht nomi dein Okay, KI zu nutzen."
    : "Dafür braucht nomi dein Okay für die eigene Stimme.";
  return Response.json({ error: message, consent: e.kind }, { status: 428 });
}
