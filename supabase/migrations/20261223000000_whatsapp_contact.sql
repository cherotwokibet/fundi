-- A tap on WhatsApp on a mechanic's card is logged like a tap on Call.
-- Same table, same access rules: anyone can log a tap, only admins and the
-- mechanic read them.
alter type public.contact_kind add value if not exists 'whatsapp_tap';
