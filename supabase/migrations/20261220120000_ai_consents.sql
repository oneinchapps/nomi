-- Zustimmung pro Person, bevor nomi Daten an KI-Dienste schickt (Apple verlangt das ausdrücklich).
-- claude: Antworten, Vorschläge, Import, Kochfragen (Anthropic). voice: nomis Stimme (ElevenLabs).
-- null = noch nicht gefragt, false = abgelehnt, true = zugestimmt. Gilt pro Konto, auf allen Geräten.
-- Die Edge Functions prüfen sie selbst (service_role), damit niemand an der App vorbei Daten schickt.

create table public.ai_consents (
    user_id uuid primary key references auth.users on delete cascade default auth.uid(),
    claude boolean,
    voice boolean,
    updated_at timestamptz not null default now()
);

alter table public.ai_consents enable row level security;

create policy "Jede Person sieht nur die eigene Zustimmung" on public.ai_consents
    for select to authenticated using (user_id = auth.uid());
create policy "Jede Person legt nur die eigene Zustimmung an" on public.ai_consents
    for insert to authenticated with check (user_id = auth.uid());
create policy "Jede Person ändert nur die eigene Zustimmung" on public.ai_consents
    for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

grant select, insert, update on public.ai_consents to authenticated;
grant select on public.ai_consents to service_role;
