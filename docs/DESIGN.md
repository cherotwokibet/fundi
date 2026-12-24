# Design rules (owner app)

Full reasoning and before/after screens: https://claude.ai/artifact/SngcAzUst8vE8KrQKrBQrU

## Rules

- One orange button per screen: the main action. Everything else is quieter.
  (The code still calls the orange `lime` and the graphite `forest`.)
- The main button sits low on the screen, in one-handed thumb reach.
- Nothing is sent to a mechanic until the owner taps **Request this mechanic**.
- Calling is never blocked: every mechanic card has Call, whatever the status.
- Every wait has a way out: call the mechanic, call someone else, or cancel.
- Status is always in words, never colour alone.
- Red is only for emergency numbers and cancel. Amber is only for warnings and "Busy".
- Tap targets are at least 48 px tall. Text is at least 13 px.
- Layouts must hold at 320 px wide with text at 1.5 times size (there are tests for this).
- No ratings or stars until real reviews exist (Phase 2).
- The two home actions are tiles with an icon, a title, one line saying what happens, and an arrow.

## Screen sizes

- Under 900 px wide (phones, upright tablets): one column, capped at 560 px and centred.
- 900 px and wider (laptops, desktops): home is two columns (main action left; browse,
  how it works and safety right) and Browse shows two cards per row. Forms and the
  request screens stay 560 px wide and centred; they do not stretch.
- Bottom sheets are never wider than 560 px.
- The desktop home must fit a 1280 x 600 window without scrolling.

## Palette (`lib/ui/theme.dart`)

Two looks (24 Dec 2026). **Car owners** keep the forest green and lime on the warm
off-white page (`#17392C`, `#D8F27E`, `#F8F6F1`): owners preferred it, and it reads as
calm and safe. **Mechanics, garages, parts shops and the admin** use the workshop look
below (graphite and safety orange). Owner screens import `owner_theme.dart`, which gives
the owner colours the usual names (`forest`, `lime`, `page`...), and open in
`OwnerTheme` / `ownerRoute`. Shared widgets (BigButton, ActionTile) read `Brand.of(context)`,
so they follow whichever look they are in. The table is the workshop look.

| Name | Colour | Used for | Contrast |
| --- | --- | --- | --- |
| forest (graphite) | `#1E2329` | Hero card, dark buttons, text on orange | White on it 15.8:1 |
| lime (safety orange) | `#FF8F1F` | The one main button per screen, badges | Graphite on it 6.9:1 |
| page | `#F3F4F6` | Background, a cool concrete grey | Ink on it 16.0:1 |
| ink | `#15191E` | Body text | 16.0:1 on page |
| muted | `#58606A` | Secondary lines | 5.8:1 on page, 5.2:1 on tint |
| tint | `#E6E9ED` | Second button, quiet panels | Graphite on it 13.0:1 |
| Available pill | `#135C37` on `#DCEFE2` | Status | 6.7:1 |
| Busy pill | `#7A4B00` on `#FCEBC7` | Status | 6.3:1 |
| Other pills | `#4A4E52` on `#EAEBED` | Not confirmed, offline | 6.8:1 |

Why these colours: a workshop, not a bank or a farm. Graphite is steel, tyres and the
inside of a toolbox; safety orange is the colour of hazard tape, jacks and work vests, and
it says "look here" on a dark or grey page. Green is kept only for what means good (in
stock, available, fits, WhatsApp), so it never competes with the orange button. Orange is
never used as text on white (2.3:1); on white it is a fill with graphite text.

Orange, not yellow (decided 24 Dec 2026): in the safety-colour standards (ANSI Z535.1,
ISO 3864) yellow means "caution", and in this app amber already means warnings and
"Busy", so a yellow main button would look like a warning. Yellow is also unreadable
on white and is MTN's colour in East Africa. Orange is the colour people pick most for
speed, which fits "my car broke down, help now". Orange can read as cheap on its own;
the graphite (grey reads as quality) carries most of the page, so orange stays small:
one button, badges, a dot.

The mechanic's Available / Busy / Offline switch lights the chosen one in its own colour
(green, amber, grey, with graphite text), so it reads the same way owners see it.

The minimum for normal text is 4.5:1 (WCAG AA).

## Type

Headings: Inter Tight ExtraBold, bundled in `assets/fonts` (SIL Open Font License).
Body: the phone's own font (Roboto on Android).

## Emergency numbers

The safety sheet shows 999, 112 and Kenya Red Cross 1199. 911 is left out because
sources disagree on whether it works on every network. Check these once a year.
