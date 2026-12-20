-- Einzelpositionen eines zusammengezählten Eintrags („2 Knoblauchzehen“ + „1 Zehe Knoblauch“),
-- so wie sie aus Rezept oder Eingabe kamen. Die App zeigt sie ab zwei Positionen klein unter dem Namen.
alter table public.shopping_items
    add column parts jsonb;
