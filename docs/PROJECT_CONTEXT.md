# Fundi — project context

Read this first when picking the project up in a new session or on another machine.

## What it is

A platform that connects car owners with verified mechanics and garages in Nairobi.
`fundi` is a working codename; the brand name is not chosen yet.

**Core promise:** "My car has a problem. Connect me with a verified mechanic who can sort it out."
The owner never diagnoses the car, picks a repair category or signs up to get help.
Every screen is tested against one question: does this make the owner do more?

## Decisions already made

- Two actions on the home screen: **Find me a mechanic** and **Browse and call**.
- Calling is never blocked by sign-up, booking or payment.
- The mechanic diagnoses, not the app. Note, photo and voice note are optional.
- **No self-onboarding (19 Nov 2026).** Only an admin adds garages, mobile mechanics and parts
  shops, with the phone numbers of their people. Signing in links a person to what they were
  added to; an unknown number gets nothing. Sign-in itself stays open because car owners need it.
- Spare parts are a **trade-only marketplace**: only approved garages and mechanics (and their
  helpers), parts shop owners and workers, and admins can see it. Owners never see a parts catalogue.
  Built ahead of the Phase 3 gate at the project owner's request (19 Nov 2026).
- Insurance is an optional later pathway, not part of the MVP.
- Paying in the app is optional for the owner; money is held until the job is confirmed (Phase 2).
- Stack: Flutter (one codebase) + Supabase (Postgres, PostGIS, Auth, Storage). Payments: IntaSend first, own Daraja paybill later.
- "Available" expires after 4 hours on the server clock; stale status shows as "Availability not confirmed".
- Nobody is shown to owners, or approved, before the identity check is passed.

## Phases

1. **Find and call** — owner app, admin onboarding of mechanics, availability, verification, admin console.
2. **Match, quote, pay** — owner phone sign-in, live matching, itemised quotes, M-Pesa, reviews, complaints.
3. **Parts for mechanics** — supplier portal, fitment, mechanic ordering.

Gates: 90 verified providers live before Phase 2; 300 paid jobs in the pilot before Phase 3.

## Look and feel: photos, garage portal, parts shopping (8 Dec 2026)

M-Pesa and real text messages wait on the IntaSend and SMS provider keys; this pass
was the design. Photos: 16 from Pexels (free licence, no credit needed; credited
anyway in `assets/photos/CREDITS.md`), resized and compressed to 1.5 MB in all, kept
in `assets/photos/`, named in `lib/ui/photos.dart`. They set the scene only and do not
show anyone listed on Fundi. A part with no photo of its own shows its aisle's
picture marked **Example photo**, so nobody takes it for the part.

- **Garage portal, laptop:** green sidebar (name, Verified, Available / Busy /
  Offline, Spare parts, Parts orders, Sign out); a photo welcome with the
  availability in plain words; four number tiles (new requests, write the price,
  waiting for owner in KES, approved work in KES); the job board with a wider New
  requests column and a line in each empty column saying what lands there. With no
  requests and no jobs, no empty board: one card says why and offers **I am
  available now**, plus the four steps of a job.
- **Garage portal, phone:** the availability card has a photo; new requests stay
  near the top; spare parts is a photo card.
- **Spare parts:** a photo header holding the search, **Shop by aisle** photo tiles
  (tap to see only that aisle; replaces the four word chips), product cards with a
  photo, two or three a row on a laptop. Store cards get a cover photo and the store
  page header a photo behind the green.
- **Sign-in:** the left panel gets a photo per portal (mechanic, parts shelves,
  garage yard). **Owner home:** a mechanic photo behind *Car trouble?*, and on a
  laptop a photo card with the checks promise fills the empty space. No new steps.

- **Add / change a part (shop):** four numbered sections (what it is, which cars it
  fits, aisle and condition, price and stock). Common makes are one-tap chips. The
  aisle is picked from the part name (*brake pads* → Brakes) and marked **Picked
  from the name** until the shop chooses one, so parts stop landing in Other; an
  old part still in Other gets a suggestion when opened. Photo from camera or
  gallery. A live card shows how garages will see the part; on a laptop the photo,
  card and save button sit on the right, on a phone the save button stays at the
  bottom.
- **Store page:** the header is full-width with the store's photo behind the green,
  initials badge, back arrow and a readable WhatsApp icon.

- **Orders (shop and mechanic):** each order card shows its number, how long ago,
  Pickup or Delivery, the buyer with a call button, each part with its aisle
  picture and unit price, the total, the buyer's note, and one full-width next
  step. A new order not confirmed after 15 minutes is marked **Waiting 20 min** in
  amber. Shop board on a laptop: number tiles with icons (new orders in lime when
  there are any), coloured columns, and an empty column says what lands there. On
  a phone: a green summary card (shop, new / getting ready / ready counts), each
  group with a line on what to do, and done orders as a short list. The mechanic's
  **My parts orders** shows where each order stands in words and a four-step bar
  (ordered, confirmed, ready or on its way, picked up or arrived).

- **Customers (shop):** four number tiles with icons (two by two on a phone), a
  search by name, area or phone, and sort by spent most, most orders or ordered
  lately. On a laptop a table (customer, orders, spent, last order, call and
  WhatsApp); on a phone a card per customer with the three numbers side by side.
  **Regular** marks 3 or more orders; **Gone quiet** marks no order for 30 days,
  and a note on top says how many have gone quiet, since a call often brings them
  back.

- **Customer side, shop style (store list and store page):** laid out like a big
  online shop. A white top bar stays put: on the store list the Fundi parts mark,
  *Search every store for a part* and My orders; on a store page the store's
  mark and name, a search of that store, and a cart button with the count.
  Store list: photo banner (*Spare parts from checked Nairobi stores*, Compare
  prices), **Shop by aisle** photo tiles that open the all-store search on that
  aisle, store cards, and *How it works* in three steps. Store page: a photo
  banner (name, area, about, Call, WhatsApp), four info cards (trade only,
  delivery or pickup, where to collect, hours), Order again, aisle photo tiles,
  the car bar, then a product grid of 2 columns on a phone up to 5 on a laptop.
  Each product card: square photo (a shop's own photo kept whole on white; the
  aisle picture otherwise, marked Example photo), tags on the photo (Fits your
  Toyota, Used, Popular), aisle, two-line name, fits, price, stock, and a
  full-width **Add to cart** that turns into a − qty + stepper. Out of stock is
  greyed with a label. A part opens as a sheet on a phone and a two-column window
  on a laptop. The page ends with the store's details and how buying works. On a
  laptop the cart bar floats bottom-right.

- **Checkout:** three numbered steps: 1 Your cart (part pictures, − qty +, line
  totals), 2 How do you get it (pickup or delivery side by side on wider screens,
  then where to deliver), 3 a note for the store. An **Order summary** (store,
  parts, delivery or pickup fee, total, pay the store on arrival or collection,
  the store confirms first, cancel until confirmed) sits on the right on a
  laptop with the send button; on a phone it ends the page and **Send order ·
  KES …** stays pinned at the bottom, with any error (like *Say where to
  deliver*) shown right above it. Ordering for a job says so at the top. An
  empty cart offers Back to shopping. **Order sent:** a green card (order
  number, total, pickup or delivery), *What happens next* as a timeline, the
  parts and total, Call and WhatsApp, and Back to the store pinned at the bottom.

- **My parts orders (buyer):** a green header that says how things stand (*1
  order is ready for you*) with Open, Ready and Spent in 30 days; filters
  **Open · n / Done · n / All · n** (Open first when anything is open) and a
  search by part, store or order number. Each order shows its progress bar,
  part pictures and total; Cancel order (only before the store confirms) asks
  first. Two columns on a laptop, pull down to refresh, and an empty state
  with Find parts.

- **Store Home (store admin dashboard):** a store now lands on **Home**, before
  Orders. A green header greets the shop, says what is waiting (*1 new order is
  waiting for you to confirm*) and has **Add a part** and **See your store**.
  Four numbers: collected in 7 days (against last week), orders in 30 days,
  buyers in 30 days, parts in stock (and how many are running low). An orders
  chart for the last 14 days; **Needs you now** (new orders, orders to get
  ready, waiting for pickup, parts running low or out, parts without a photo),
  each a tap away; **Latest orders** with their status; **Top sellers** in 30
  days. On a phone it is one column with Needs you now first, and the bottom
  bar reads Home, Orders, Parts, Customers, Store. Worked out from the store's
  own orders and parts, so no new backend call.

- **Our parts (store admin):** title with how many parts, how many buyers see
  and what the stock is worth, and **List a part**. Filters with counts: All,
  In stock, Running low, Out of stock, Hidden. Search by part, number, make or
  model; sort by name, least stock, or price; aisle chips. On a laptop a table
  (photo, part and fitment, aisle, price, a − n + stock stepper, status); on a
  phone one card per part with the same stepper. A part with no photo shows its
  aisle's example picture faded with a camera on it. No parts yet shows *List
  your first part*.

- **Storefront (store admin):** the details in three numbered cards: 1 About
  your store (what you sell, opening hours), 2 Pickup (where buyers collect),
  3 Delivery (a We deliver switch, then the fee in KES and where and when).
  A **live preview** of the top of the store page (cover photo, name, area and
  hours, about, pickup, delivery fee) follows what is typed. A checklist says
  how complete the page is. The address card has See it as buyers do, Copy
  link and Share on WhatsApp. A **save bar** stays pinned at the bottom and
  says *You have changes buyers do not see yet*, *Saved. Buyers see it now.* or
  the error. On a laptop the form is on the left and preview, checklist and
  address on the right. The About box grows with its text so dragging over it
  scrolls the page on a phone.

- **Customers, second pass:** the four numbers now carry a line each (average
  order, share of the month in the last 7 days, how many regulars). Groups with
  counts: All, Regulars, New this month, Gone quiet (the gone-quiet banner opens
  that group). Sort chips sit beside the search. On a laptop the table adds an
  average order and a bar comparing each customer's spend with the best one.
  **Tapping a customer** opens their page (a side panel on a laptop, a sheet on a
  phone): call and WhatsApp, orders, spent, average, what they buy most, and
  every order with its status. Uses the store's orders already loaded, so no
  new backend call.

- **Store Orders, second pass:** the board now uses the full width (three
  columns with a coloured top edge per stage), so part names no longer wrap.
  **Running low** is a slim amber strip above the board with a chip per part
  (tap to update stock). A search (order number, buyer, phone or part) and an
  **Open · n / Done · n** switch sit by the title. **Done** is the order history:
  a table on a laptop (order, buyer, parts, placed, total, status, and the total
  collected) and a list on a phone; cancelled totals are struck through. On a
  phone the switch fills the width and the running-low strip moves below the
  orders.
- **Store page, second pass:** a **Selling fast here** row shows the store's
  best sellers from the last 30 days, ranked with a "#1 · 4 sold" badge and an
  Add button on each card. It shows only when there is no search or aisle
  picked. Once the aisle tiles scroll out of view, a slim aisle bar pins under
  the search: aisle chips, the car you set, and the sort (on a laptop). Tapping
  an aisle there jumps to the parts. The cart bar total stays on one line.
- **Cart, second pass** (the top of checkout): a strip names the store, says
  one order goes to one store, and has **Add more** to go back (hidden when
  ordering for a job). Each line shows the aisle, what the part fits, its
  condition and part number, the line total (and the price each when more than
  one), and a stock note when stock is low or the cart holds all of it.
  **Remove** takes a part out with **Undo**, and so does the bin on the
  stepper. **Empty** clears the cart after a check. **You might also need**
  offers the store's popular parts that are not in the cart, one tap to add.
- **Order placed, second pass:** the green banner gives the order number large
  with a copy button, and the total, pickup or delivery, part count and time.
  **Where it stands** is a timeline with "Next" on the store's confirmation.
  A **Pickup** or **Delivery** card says where to collect (and the hours) or
  where it goes (and when), with the buyer's note and, for a job, that it shows
  on the job. **Your order** is the receipt with photos, parts, delivery fee,
  total and how to pay. **Need to change something?** explains cancelling and
  has Call and WhatsApp. At the bottom: **My orders** and **Keep shopping**
  (**Back to the job** when ordered from a job). Two columns on a laptop.
- **My parts orders, second pass:** open orders are grouped by stage, what
  needs the buyer first: **Ready for you**, **Being prepared**, **Waiting for
  the store**, each with a count and a line on what it means. On a laptop the
  three stages sit side by side as columns. A ready order has a lime edge and
  top strip and a note on what to do ("Ready at the store. Bring KES 4,200 and
  the order number"); an order still waiting says it can be cancelled until
  the store confirms. Done and All are grouped by month, in two columns on a
  laptop that leave no gaps between cards.
- **Store list, second pass:** the banner adds a line of facts (stores, parts
  in stock, how many deliver). Under it, a strip shows the buyer's open orders
  ("1 order is ready for you", in lime when something is ready) and opens My
  orders. Stores can be narrowed to **All stores**, **Delivers** or **Ordered
  before**, and sorted by most parts, nearest or A to Z. Store cards have a
  taller cover with tags ("You ordered here 2 times", "Delivers"), the store's
  badge over the photo, where it is, and an **Open store** line.
- **Compare prices, second pass** (the search across every store, titled
  "Compare prices"): the same part from different stores, matched on part
  number (or name and aisle when there is none), is one card: "2 stores have
  it", "From KES 2,900 · save up to KES 500", then a row per store, cheapest
  first, marked **Lowest** or "+KES 500", each with Call and Add. A part only
  one store has gets its own card with the store in a strip and "Only 2 left"
  when stock is low. Above the results: the price range and how many parts more
  than one store sells, **New or used / New / Used**, and a sort (cheapest
  first, nearest store, most in stock, A to Z). On a phone the store rows put
  the price and buttons on a second line.
- **Part details, second pass:** on a laptop the part opens as a large window
  (photo on the left, everything else on the right); on a phone, as a tall
  sheet. It shows the price and stock, how many sold here in the last 30 days,
  a fit box ("Fits the Toyota Probox 2016" in green, or "Check with the
  store"; "Fits all makes" when the store listed no makes) with **Check my
  car**, the add button with the price on it (a quantity stepper once in the
  cart), the details (fits, part number with a copy button, condition,
  aisle), how to get it (pickup, delivery fee, pay on collection), the store
  with Call and WhatsApp, and up to six more parts from the same aisle.

No database change. 96 Flutter tests, 17 SQL test files.

## Several photos and a description per part (8 Dec 2026)

Stores can add **up to 5 photos** and a **description of up to 1,000
letters** to each part.

- **How it is stored:** `parts_listings.photo_paths` (a list, cover first)
  and `parts_listings.description`. Chosen over a separate photos table: five
  photos at most, always read with the part, and the order is the list's
  order, so there is nothing to join or keep in step. `photo_path` stays as
  the cover: a trigger sets it to the first photo, so lists, search and store
  pages need no change and only carry the cover. An app from before this
  change that sets only `photo_path` still gets a one-photo list.
- **Rules in the database:** at most 5 photos and no empty slots; every photo
  must sit in the store's own folder (`shops/<store id>/...`, no `..`); the
  description is trimmed, blank becomes none, and over 1,000 letters is
  refused. A store can now delete its own photo files (not another store's);
  the app deletes the files of photos taken off a part. Migration
  `20261208000000_part_photos.sql`, test `part_photos_test.sql`.
- **Files:** each photo is its own file, `shops/<store>/<part>/<time>.jpg`,
  made smaller on the phone first (1600 px wide, quality 80) by the picker.
  Signed links are reused for 8 minutes so swiping does not fetch a photo
  again.
- **Store side (Add or change a part):** "Add photos" offers Take a photo or
  Choose from gallery (several at once, up to the room left). The first
  photo shows large with a **Cover** tag; under it, small photos with an ×
  to take one off (with Undo) and a + tile while there is room. Tapping a
  small photo makes it the cover. "3 of 5 photos". A Description box with a
  counter sits under the part number. The preview card shows how many
  photos there are.
- **Buyer side (part details):** the details load the part's photos and
  description when they open (lists only carry the cover). Photos swipe; on
  a laptop there are arrows and thumbnails, on a phone dots; "2/3" on the
  photo. Tapping a photo opens it full screen on black, where it can be
  zoomed. **About this part** shows the description, with Read more when it
  is long.
- In sample mode photos are kept in memory, so they show while trying the
  app and are gone on reload.

98 Flutter tests, 18 SQL test files.

## Our parts (store admin), second pass (8 Dec 2026)

- Four numbers on top, each a way into the list: **Shown to buyers** (8 of 9,
  stock value), **Sold, last 30 days** (KES and parts, from the store's own
  orders; tap to sort by best sellers), **To restock** (out and running low;
  tap to see them) and **Need a photo** (and how many have no description).
- A **No photo** filter next to In stock, Running low, Out of stock and
  Hidden; a **Best sellers** sort.
- Each part shows how many sold in the last 30 days and how many photos it
  has. The price is a button: tap it to change the price in a small window
  (it must be above 0). A menu on each part: **Change details**, **Change
  price**, **List a similar part** (the form filled in from it, without its
  photos or stock, saved as a new part) and **Hide from buyers** / **Show to
  buyers**, with a message saying what changed.
- On a laptop, parts can be ticked (one by one or all) and shown or hidden
  together from a bar over the table.
- Fix: changing stock, price or shown/hidden from the list used to drop the
  part's description. Changes from the list now keep everything else.

No database change. 99 Flutter tests, 18 SQL test files.

## Compare prices: even grid, aisles and photos (10 Dec 2026)

- Live search left out each part's aisle, so every part read "Other" and the aisle
  tiles filtered nothing. Migration `20261210000000_search_parts_category.sql`
  adds `category` to `search_parts`. Applied live.
- Part cards are now an even grid: cards in a row share one height so prices and
  buttons line up, and a part several stores sell is one card like the rest
  (it no longer spans two columns and leaves holes). Laptop: photo across the
  top. Phone: a small photo on the left with the price beside it.
- Each store in a "2 stores have it" card has two lines, so its whole name fits.
- Netlify now sends the app's own files with `Cache-Control: no-cache`, so a
  deploy shows on the next reload rather than an old cached copy.

## Personal demo links and UAT of every role (9 Dec 2026)

An admin can now send one person a link that opens a full Fundi to try:
`<site>/demo/<code>`. It is made under Admin, **Demo links**: write who it is
for, pick how long it works (1 day to 1 month, or a date), and copy the
message, which reads:

> Hello Collins, here is your personal demo of Fundi. <link> Open it on the
> phone or computer you will use: it works on that one device, ends on
> 8 Jan 2027, 17:00 and uses sample data. Inside, "Open the admin" shows the
> staff side too. Please keep the link to yourself.

How it works:

- **The link is checked on the server** (`demo_passes`, migration
  `20261209000000_demo_passes.sql`). The first device that opens it keeps it;
  another device is told the link is in use elsewhere. The admin can free it
  for a new device or end it at once. Codes are 12 random letters and digits.
  Every admin step is in Activity. Rules are tested in
  `supabase/tests/demo_passes_test.sql`.
- **The demo itself runs in the browser on sample data**
  (`lib/data/sample_world.dart`). It never touches real people, and starts
  fresh when the page reloads. The device is remembered with
  shared_preferences.
- **Who you can be**: a car owner near Kasarani; Baraka, a mobile mechanic
  on his own; Brian, a mobile mechanic who goes out for Kasarani Auto Garage;
  the garage owner; Akinyi, the garage's staff, who orders parts for the
  garage; a parts shop owner and the counter staff; a mechanic buying parts;
  and the admin. A strip on top says who you are, with **Switch**.
- **One repair end to end on one device**: a request sent as the owner shows
  up in that mechanic's portal (the demo home says who has it). Taking it,
  the price, approval, done, rating and complaints flow both ways.
- **The sample world**: 8 approved garages in different areas (Kasarani,
  Industrial Area, Westlands, Ngong Road, South B, Ruaka, Karen, Eastleigh),
  3 mobile mechanics tied to a garage and 5 on their own, 2 listings waiting
  for checks, 3 garage staff. There are 6 parts shops with 35 parts for
  Toyota, Nissan, Subaru, Mazda, Mitsubishi, Isuzu, Honda, Mercedes, BMW,
  Volkswagen and Audi: new, used and refurbished, with photos. Past orders
  are included. Every name starts with "Sample:". The part and shop photos
  are 22 new Pexels photos, credited in `assets/photos/CREDITS.md`.

UAT (`test/demo_test.dart`, 18 checks): every role, garage staff included,
opens and shows its own work; the owner-to-mechanic repair; one device per
link. On the deployed build, all 9 sides were clicked through on a phone and
a laptop with no errors. Fixed along the way:

- A mechanic marked Available with no end time was told "Owners see you as
  offline".
- A long delivery note ran off its chip in the stores list.

**The same sample on the live test project.** `supabase/seed/test_project_sample.sql`
(test project only, never production) adds the same 18 listings, 3 garage staff
and 6 shops with 35 parts. Running it again does nothing. Their parts use photos
shipped with the app (`assets/photos/...`), which the live app now shows as they
are. Sign in with these numbers through the test codes page:

| Who | Number | Link |
| --- | --- | --- |
| Baraka, mobile mechanic on his own | 0711 000 001 | /garage |
| Brian, mobile mechanic for Kasarani Auto Garage | 0711 000 014 | /garage |
| Kasarani Auto Garage, owner | 0711 000 010 | /garage |
| Akinyi, Kasarani Auto Garage staff | 0711 000 013 | /garage |
| Kirinyaga Road Spares, owner | 0711 000 002 | /parts |
| Peter, Kirinyaga Road Spares counter | 0711 000 003 | /parts |
| Other garages | 0711 000 020 to 080 | /garage |
| Other shops | 0711 000 004 to 008 | /parts |

**Demo links handed out (23 Dec 2026).** On the test project: Boniface, Collins and
"Tester 1" to "Tester 5", all ending 8 Jan 2027, 17:00 Nairobi. The codes stay out of
the repository; see Admin → Demo links. Each tester got a PDF of the test links and
sample sign-in numbers with only their own demo link, and without the test codes link
or the admin number (they ask for codes). These PDFs are not kept in the repository.

**The demo admin sees the visitor's own requests (23 Dec 2026).** What the visitor
sends as the car owner shows first in the admin's Live requests, marked "You, <area>",
next to the invented examples. Its stage follows what they do as the mechanic (waiting,
taken, price sent, working, done) and as the owner (cancelled). A problem they report
shows in Complaints with the mechanic, the job cost and the refund number, and the
admin's decision and refund reach the owner's and the mechanic's screens. The sample
owner keeps a history of requests (`SampleProviderRepository.history`), and
`SampleAdminRepository` takes the owner as an optional second argument. Request ids in
sample mode now start with six random hex characters, so each has its own reference.

**The demo bar stays on every screen (23 Dec 2026).** `DemoFrame` holds its own
navigator, so screens opened inside a role (the waiting screen, a quote, a store) open
below the DEMO bar and Switch is always in reach. Switch returns to the role picker;
"back to the start" buttons inside a role return to that role's first screen. The inner
area is its own semantics container, so the bar stays readable to screen readers.

**Design pass: owner home, mechanic cards, admin tiles (23 Dec 2026).** Modelled on
listing sites people already use.
- Mechanic cards (Mechanics nearby, home): a green band at the top with their initials,
  or their own photo once they add one (never a stock photo: a picture on a card must
  be of that mechanic). On the band: an "ID checked" badge (only when the ID check
  passed), the rating, and whether they are free. Below: the fee in large green type,
  icon facts (comes to you or garage, distance, area), the checks in words, and Call
  and WhatsApp side by side. WhatsApp opens a chat with "Hello, I found you on Fundi.
  I need help with my car." (`whatsAppOpenerProvider`, overridden in tests). A WhatsApp
  tap is logged in `contact_events` as `whatsapp_tap` (migration
  20261223000000, applied live 23 Dec 2026), apart from `call_tap`; same access as
  calls: anyone logs a tap, only admins and that mechanic read them. The admin
  overview's "Owners reaching mechanics" panel (key `admin-contacts`) shows the last
  7 days: calls, WhatsApp, "helped" (share of calls), the call/WhatsApp split, and
  the 5 mechanics contacted most (tap opens the listing). Data from
  `admin_contacts(p_days)` (migration 20261223010000, admins only, Nairobi days,
  applied live 23 Dec 2026). The sample admin invents counts for approved sample
  listings and adds what the visitor tapped as the owner.
- Mechanics nearby: up to 1240 px wide, three cards a row on a large screen, two on a
  tablet, one on a phone; cards in a row are the same height.
- Owner home: top-bar links on a wide window (Find a mechanic, Mechanics nearby,
  Accident help), then "Free near you now" with the three nearest free mechanics and
  See all, then a green footer (what Fundi is, links, how we check). On a phone the
  first screen is unchanged; two cards follow below it.
- Admin overview tiles: an icon in a tinted square, larger numbers; both turn red
  when the tile needs the admin.
- Headings are less tightly spaced (letter spacing -1.2% of the size, was -3%).
- Mechanic and garage job board (laptop): three white lanes instead of five grey
  columns: Needs you now (new requests, then prices to write), In progress (waiting for
  the owner, working) and Done. Each lane is as tall as what is in it, each stage keeps
  its heading and count inside the lane (keys `board-<stage>`, lanes `lane-now`,
  `lane-progress`, `lane-done`), and job titles have room for two full lines. "Today"
  and the number tiles use the heading font.
- Parts stores page (trade buyers): a "Parts in stock" row under the hero, four cards
  on a laptop (six that swipe on a phone), each from a different store and aisle where
  it can be: photo, condition, price in large green type, name, store. A tap opens
  Compare prices already searching for that part (`PartsMarketScreen(query:)`); See
  all opens it empty. Section headings (Parts in stock, Shop by aisle, Stores, How it
  works) have an icon in a lime square and a short line under them.
- Parts stores front page, redesigned (24 Dec 2026), in `lib/ui/market_sections.dart`,
  after Baymard's product-list and category research. From the top: every aisle as a
  link under the header (keys `nav-all`, `nav-aisle-<code>`; it scrolls sideways on a
  phone) and a cart button with a count (`store-cart`; empty says so); a full-width
  photo hero with three promises (checked stores, trade prices, pay when you collect)
  and a white finder card over its edge: Part, Car make, Find parts (`finder-part`,
  `finder-make`, `finder-go`) and four often-wanted chips (`finder-quick-<i>`), which
  open Compare prices with the part and make filled in (`PartsMarketScreen(make:)` is
  new); open orders; Buy again, the buyer's collected orders newest first with Order
  again (`stores-buy-again`, `buy-again-<order id>`); Parts in stock as a row that
  scrolls, four in view on a laptop with arrows, the first four from four different
  stores (`stores-in-stock`, `stores-in-stock-all`, `-prev`, `-next`); each card shows
  the price, what it fits, the stock ("Only 2 left" when low) and the store; Shop by
  aisle as a photo grid, busiest aisle large, each with "From KES x · n parts"; a dark
  Shop by car make band with part counts (`stores-makes`, `make-<make>`); the stores
  list as before; How it works; How paying works in four cards (nothing to pay now,
  the store confirms, collect then pay, delivered then pay; paying in the app comes
  later; `stores-paying`); a dark footer with aisle and order links and Back to top
  (`market-footer`, `market-top`). The page scrolls as one column, so every section
  is built at once.
- Store page, part details and checkout, second pass (24 Dec 2026): the app's own
  stand-in photos are workshop scenes, so `PartPhoto` now fills the frame with them
  everywhere (grid, Order again, part details, cart, receipt); a shop's own photo is
  still shown whole on white, and the full-screen viewer always shows the whole photo
  (`whole: true`). A part card leads with the price in large green type, then the name,
  what it fits (car icon), a stock dot ("38 in stock", "Only 2 left") and Add to cart;
  the aisle label is gone from the card. On a laptop (1100 px and wider) the store's
  aisles sit in a column left of the grid, each with a small photo and its count, the
  chosen one shaded (`store-cat-all`, `store-cat-<code>`), with the car bar under
  them; narrower screens keep the photo aisle row. Part details: the price is 32 px
  green, with three promises under it (checked store, the store confirms first, pay
  the store, not the app; `detail-trust`), and the add button runs the full width of
  its column on laptop and phone. Checkout step titles, Order summary and the total
  use the heading font, the total in green.
- Every part opens its details (24 Dec 2026). Before, only parts on a store's own
  page did: a part on the front page went to a Compare prices search, and Compare
  prices cards opened nothing. Now `showPartDetails` (store_screen.dart) opens the
  same details dialog (laptop) or sheet (phone) from anywhere; it fetches the store,
  every photo and the store's other parts in that aisle. From the front page, Add to
  cart puts it in the store cart (same one-store-per-order question, now shared as
  `addToStoreCart`), and "Compare its price in every store" (`detail-compare`) opens
  Compare prices. In Compare prices, the photo and name (`open-<part id>`) or a
  store's row (`offer-open-<part id>`) open that offer; adding there fills the
  Compare prices order list. Front-page cards now say "View details". Compare prices
  shows its prices in the heading type.
- My orders and store owner pages, light pass (24 Dec 2026). A collected order shows
  only its "Collected" line, not the four-step bar (every step is done), so the Done
  tab is shorter to scan; open and cancelled orders are unchanged. Order totals use
  the heading type, dark (grey when cancelled), on the buyer's and the store's
  cards. The store owner pages were already in good shape and kept their layout; the
  big numbers on their summary cards (Home, Orders, Our parts, Customers) now use the
  heading type like the buyer side.
- Workshop colours (24 Dec 2026). The forest green and lime looked like a farm or a
  bank, not mechanics. The whole app is now graphite (`#1E2329`: steel, tyres, the
  inside of a toolbox) with safety orange (`#FF8F1F`: hazard tape, jacks, work vests)
  for the one main button, on a cool concrete-grey page (`#F3F4F6`). Green stays only
  for what means good: in stock, available, fits, WhatsApp. The names in
  `lib/ui/theme.dart` did not change (`forest` is the graphite, `lime` the orange); the
  hard-coded greenish greys and pale greens in the screens were moved to the same
  steel greys and pale oranges, and the web app's bar colour matches. Every text pair
  is still at least 4.5:1 (table in docs/DESIGN.md); orange is never text on white.
  The mechanic's Available / Busy / Offline switch now lights the chosen one green,
  amber or grey, so it no longer looks like an orange button. Checked in the browser
  for every role: owner home, Find a mechanic, the mechanic's Today page (laptop and
  phone), parts market, a store page and the admin overview. Layouts did not change.
- UAT round (26 Dec 2026), every role in the browser on the demo link, laptop and phone,
  plus the connected story: owner asks → Baraka takes it → sends a price → owner
  approves → job done → owner rates; and Baraka orders a part → it arrives at Kirinyaga
  Road Spares' Orders board. No page errors anywhere. Fixed:
  - Owner home said "<mechanic> said yes, they are on the way" while a price was
    waiting. The repair card now reads the quote: "<mechanic> sent a price: KES 800 /
    approve or decline", then "You approved KES 800". The My repair subtitle also says
    "Their price is below: approve it or decline" while one is waiting. (New test.)
  - The mechanic's circle on My repair showed "SB" (from "Sample: Baraka"); it now uses
    the same initials as the cards ("BM"), `personInitials` in provider_card.dart.
  - "Order sent" said "1 parts"; now "1 part" (`partCount`).
  - Garage staff, and a garage's or mechanic's Spare parts link, opened the older
    Compare prices screen; they now open the parts front page (the same one "Mechanic
    buying parts" sees), where search and Find parts open Compare prices. Tests that
    check the Compare prices basket now go Spare parts → Find parts.
- Parts shop counter staff see only the work (27 Dec 2026, owner's decision). Staff
  (role worker, e.g. Peter) get Home, Orders and Our parts: no Customers or
  Storefront tabs; Home has the to-do list and latest orders but no sales tiles,
  14-day chart, buyer count or top sellers; Orders has no "Collected, last 7 days"
  tile and Done shows "28 done" without the KES total. Order cards keep their totals
  (staff take the money at collection). Enforced in the database by migration
  20261227000000_shop_staff_limits (`is_shop_owner`; `my_store_summary` returns null
  sales and buyer figures to staff; `my_store_customers` refuses staff), SQL test
  `shop_staff_limits_test.sql`, applied live 27 Dec 2026. The Sample repository
  does the same. Also fixed: the Open/Done switch on Orders overflowed by 1.5 px at
  800 px wide.
- Car owners back on forest and lime (24 Dec 2026). The owner said the workshop colours
  looked wrong for car owners, so the owner side (home, Find a mechanic, Mechanics
  nearby, mechanic details, waiting and quote, safety, complaint and rating sheets,
  location) is exactly as before the change. Mechanics, garages, parts shops and the
  admin keep graphite and orange. How: owner screens import `lib/ui/owner_theme.dart`
  (the old colours under the usual names, `OwnerTheme`, `ownerRoute`); `HomeScreen`
  wraps itself in `OwnerTheme`, and owner screens open each other with `ownerRoute`, so
  pages and sheets opened from them keep the owner look. `BigButton` and `ActionTile`
  take their colours from the `Brand` theme extension. A new owner screen must import
  owner_theme.dart and be opened with `ownerRoute`.
- Store owner pages (sample, 23 Dec 2026): Sample: Kirinyaga Road Spares now has 8
  weeks of invented orders (27 past orders from 9 sample garages and mechanics, one
  cancelled), so its home chart, numbers, customers (5 regulars, Ngong Road Garage gone
  quiet, new buyers) and top sellers look like a working store, and today's board has
  one order in each column. Past sales put the shelf back, so stock is as designed.
  Fixed: sample order ids came from a counter per repository, so two buyers' orders
  could share an id (both showed #01); they now come from `SampleDirectory.nextOrderId`.
  The other five sample shops get about 8 weeks each too (16 to 23 orders, generated
  with a fixed seed so every demo is the same): mostly from garages near them, a best
  customer, one buyer gone quiet, one cancellation. Cheap everyday parts sell most;
  parts over KES 30,000 (engines, gearboxes) go only to garages, alone on the order.
  The history shows on each shop's own pages, in buyers' My parts orders, and in the
  admin's Parts shops list.
- Admin Parts shops list: each card has a "Last 30 days" strip (key
  `shop-stats-<id>`): orders not cancelled and how many are open, KES collected
  (picked up or delivered), buyers, and the last order (or "None yet"); the count line
  adds KES collected across shops. Data from `admin_shop_stats(p_days)` (migration
  20261223020000, admins only, every shop listed with zeros if quiet, applied live
  23 Dec 2026). The list still shows without the strip if the numbers fail.

142 Flutter tests, 23 SQL test files.

## Admin: overview, live requests and activity, second look (9 Dec 2026)

- **Overview.** Red is kept for what needs the admin. The "Requests today" number
  stays plain; only "1 needs a look" after it is red ("2 taken · 1 needs a look").
- **Live requests.** A line beside the filter says what it shows: "Not done or
  cancelled yet. Stuck ones first", "Nobody has it, or the mechanic has not answered
  in 5 minutes", or "Every request from the last 7 days".
- **Activity.** The filters wrap onto more lines, so all five are in sight on a
  phone instead of running off the side.

No database change. 112 Flutter tests, 18 SQL test files.

## Car owner: Find a mechanic, home, safety and reports (9 Dec 2026)

- **Find a mechanic.** Common problems are one tap ("Won't start", "Flat tyre",
  "Battery is dead", "Overheating", "Strange noise", "Brakes", "Warning light on",
  "Leaking"). A tap puts the words in the note and a second tap takes them out;
  the note stays optional. Recording shows a red bar with the time and the 1-minute
  limit. A photo shows as a thumbnail and the voice note with its length, each with
  its own remove button. The button says "Find a garage" when the car can be driven.
  A line under it says nothing is sent yet. The form is one scrolling column, not a
  lazy list.
- **Your match.** The box under the mechanic now says what they will get and what
  happens next: they answer within 5 minutes or it goes to the next free mechanic,
  and the owner approves the price before any work starts. "Not this one? See 2 more
  free nearby" when there are others.
- **Owner home.** While a repair is open, a "Your repair" card sits above the main
  panel: who has it and what happens now ("Waiting for Otieno… Sent 3 min ago" or
  "Otieno said yes. They are on the way to you."). One tap opens it. The "My repair"
  button in the header stays.
- **Safety sheet.** The three steps have icons. 999 is one big red button; the
  owner's area is shown under it so they can tell the operator where they are. 112
  and 1199 follow under "Other numbers".
- **Report a problem.** Five common reasons are one tap ("Charged more than we
  agreed", "The problem came back", "Work not finished", "They did not come", "Rude
  or unsafe") and go into the message, which the owner can add to. The "too short"
  message shows on the field itself. The money-back switch says Fundi checks first
  and pays by M-Pesa. A "What happens next" box lists the three steps. The report
  card on the home screen has an icon and a "Your report" label.

## Garage: new requests, second look (9 Dec 2026)

- Each new request's header says "answer within 5 min", since after 5 minutes it
  goes to the next free mechanic. The laptop job board says the same in its top line.
- On the laptop board the photo and voice buttons use short labels ("Voice note",
  "Photo") so they sit side by side in the column.

No database change. 112 Flutter tests, 18 SQL test files.

## Admin console: numbers as people say them, tabs in sight (9 Dec 2026)

The overview, live requests, directory, shops, complaints and activity pages already had
full passes. This look fixed two things seen across them:

- **Phone numbers read the way people say them, on one line.** 0700 000 000 instead of
  +254700000000. This applies to the signed-in admin (sidebar and More), directory rows
  and the detail header, team members, parts shops, complaint headers, refund lines
  ("M-Pesa: 0700 000 000", "Refund due: KES 2,000 to 0700 000 000") and search results.
  Call and text buttons still dial the full number. A shared helper, `readPhone`, lives in
  theme.dart.
- **Mechanics & garages on a phone: every tab in sight.** "All" slid under the + button.
  On a phone the tabs now wrap. A laptop keeps one row.

No database change. 112 Flutter tests, 18 SQL test files.

## Garage: the quote form, second look (9 Dec 2026)

The job board, job page and garage home already had a recent pass, so this look focused on
the quote form:

- **An error names the line.** "Line 2: enter a price (0 is fine)" replaces "Enter a price
  for each line", and that line is outlined in red until it is fixed or removed.
- **Big prices read back with commas** under the box (KES 12,500). With a quantity above
  1, the line still shows "2 × KES 1,700 = KES 3,400".
- **Leaving asks first.** Back on a half-written quote asks "Leave without sending?" (Keep
  writing, or Leave). An empty form, or one just sent, closes without asking.

No database change. 112 Flutter tests, 18 SQL test files.

## Car owner: waiting, quote and browse (9 Dec 2026)

No new steps for owners. These changes make what is already there clearer.

- **Waiting for a mechanic says what happens next.** "Waiting 2 min. Most answer within
  5 minutes. If not, we send it to the next free mechanic for you." This matches what the
  server does. Once the request has been sent on three times, the line no longer promises
  that.
- **One bright button while a price waits.** While the owner has a price to approve,
  "Call (mechanic)" turns soft, so Approve is the one lime button on the screen. Once the
  quote is answered, the call button is lime again.
- **Mechanics nearby: every filter in sight.** On a phone, "Garages" was cut off past the
  edge of the screen. The filters now wrap onto a second line. The title and filters
  scroll with the list, so a small phone with large text (320 px wide, text 1.5 times
  size) still has room for the cards.
- **A filter that matches nobody says so.** For example, "No checked garages near here
  yet", followed by how many other checked mechanics are nearby, and "Show everyone". Before,
  it told the owner to try another area.

No database change. 112 Flutter tests, 18 SQL test files.

## Store: the part form and the empty cart (9 Dec 2026)

**Add or change a part** (shop side):

- **Bug fixed.** On a phone, boxes further down were never checked, because the list built
  them only once scrolled to. Saving without a price failed with an unclear message. Now
  every box is built and checked.
- **Problems are shown at the box.** "Enter the price", or "Must be 2020 or later" when
  the years are the wrong way round. The form jumps to the first problem. After a failed
  Save, each message clears as soon as it is fixed.
- **"Still needed"** shows above Save, for example "Still needed: the part name, the
  price". It goes away once everything is filled in.
- **The price reads back with commas:** "KES 12,500 each".
- **Leaving asks first.** With unsaved changes, Back asks "Leave without saving?"
  (Keep editing, or Leave). A form nobody touched closes without asking.

**Empty cart** (buyer side): the empty cart now has two ways on. "Back to shopping", or
"My orders" for anything already sent.

No database change. 112 Flutter tests, 18 SQL test files.

## Store: Checkout, second look (9 Dec 2026)

The buyer's checkout at /store: cart, how to get it, note, summary, Send.

- **Places delivered to before are one tap.** Choosing delivery shows "Delivered to
  before" with up to three earlier delivery places for this buyer (newest first, no
  repeats). A tap fills the box. Once a place is in the box, the suggestions step aside. A
  first delivery shows none. They come from the buyer's own past orders; nothing new is
  stored.
- **The phone bar shows the sum.** With a delivery fee it reads "Nothing to pay now. Parts
  KES 7,900 + delivery KES 300, paid when it arrives."
- **Questions first? Call the store.** The summary ends with the store's number, kept on
  one line, with call and text buttons, for checking a part before sending.
- **The note hint fits the choice:** "I will collect at 4pm" for pickup, "Call when you
  reach the gate" for delivery.

No database change. 111 Flutter tests, 18 SQL test files.

## Store: Order details, second look (9 Dec 2026)

The full view of one order, opened from Home, a customer or past orders.

- **The next step is in the view.** An open order shows its button at the foot: Confirm
  order, Ready to collect, Mark collected, and "Can't supply it" or Cancel. The shop no
  longer has to find the order again on the Orders board. Taking the step closes the view,
  and the buyer is told as before. Opened from a customer, the customer panel closes too
  and their list is fetched again, so it shows the change.
- **One line says where it stands.** For example, "New. Confirm it so the buyer knows
  you have the parts." or "Waiting for the buyer to collect. KES 3,400 to be paid when
  collected." A new order waiting past 15 minutes shows in amber, with "The buyer may look
  elsewhere." Delivery orders get their own wording (on the way, paid on delivery). Done
  orders say what was counted; cancelled ones say nothing is owed.
- **When it was placed:** "Placed today at 08:17 · 3 h ago".
- **The buyer's number** shows under their name, kept on one line, next to the call
  button.
- **The order number is shown once,** in the title, with the Pickup or Delivery tag beside
  it. The strip that repeated it is gone from this view (the boards keep it).

No database change. 111 Flutter tests, 18 SQL test files.

## Store: Our parts, fourth look (9 Dec 2026)

- The stock filters (All, In stock, Running low, Out of stock, No photo, Hidden) wrap
  instead of scrolling sideways, so on a phone "Out of stock", "No photo" and "Hidden" are
  no longer off the edge.
- An empty list says why: the search ('No part matches "gearbox"') or the filter, often as
  good news ("Nothing is running low.", "Every part has a photo.", "No part is hidden.
  Buyers see them all."). "Show all n parts" now clears the search too; before, it left the
  search in place and the list could stay empty.
- The search box has a clear (x).
- "To restock" leaves out a zero ("1 out of stock", not "1 out, 0 running low"). On a phone
  the sales tile reads "Ordered, 30 days" so it is not cut off.

No database change. 110 Flutter tests, 18 SQL test files.

## Store: the Home page, second look (9 Dec 2026)

- "Needs you now": when a new order has waited 15 minutes or more (the same mark as the
  Orders board), the row gets an amber edge and says how long: "The oldest has waited 35 min.
  The buyer may look elsewhere."
- The pickup row gives the money waiting: "KES 17,900 to be paid when collected."
- On a phone, "Needs you now" shows the first three rows and "Show n more", so the numbers
  and the chart are not pushed far down. A laptop shows every row.

No database change. 109 Flutter tests, 18 SQL test files.

## Store: the Storefront page, second look (9 Dec 2026)

- Changes typed and not saved are kept when the owner switches tab and comes back (in
  memory, per shop, until the page is reloaded). The save bar then says "Your changes from
  before are kept. Not saved yet".
- "Undo changes" in the save bar puts back what buyers see now (an undo icon on a phone).
- Save is greyed out until something changes.
- With the pickup place empty, the box warns: "Buyers see only your area (...) until you add
  a landmark."
- The pickup and delivery boxes grow with the text, so a long landmark is read in full on a
  phone.
- The preview label says "not saved yet" while there are changes.

No database change. 108 Flutter tests, 18 SQL test files.

## Store: the Customers page, second look (9 Dec 2026)

- Each customer shows their number beside their area ("Kasarani · 0711 000 001"), in the
  table, the phone cards and the customer panel. The number never splits over two lines.
- A lime "1 order open" badge marks customers with an order still open at the shop.
- The group chips (All, Regulars, New this month, Gone quiet) wrap instead of scrolling
  sideways, so "Gone quiet" is never hidden off the edge of a phone.
- Search has a clear (x). An empty result is a card that says why (the search, or e.g.
  "Nobody has gone quiet", "No regulars yet. A customer becomes one at 3 orders.") with
  "Show all n customers".
- `localPhone()` moved to `theme.dart` so the store pages and the shop pages share it.

No database change. 108 Flutter tests, 18 SQL test files.

## Store: the Orders page, third look (9 Dec 2026)

- Each stage lists the oldest order first, so the buyer who has waited longest is served first.
  The New stage's hint says so.
- On a phone, the New / Getting ready / Ready counts in the green header are buttons: a tap
  scrolls to that stage. The orders list is built in full so the jump always lands.
- Search: a clear (x) in the box; a line under it says how many open (or done) orders match,
  with "Show all orders". On a laptop, a column the search empties says "No match here"
  instead of "Nothing here", and the running-low strip steps aside while searching.
- The counts up top (laptop tiles, phone header) stay whole while a search narrows the lists.
- `PartsOrder.withStatus` takes an optional `placedAt`, used by tests.

No database change. 108 Flutter tests, 18 SQL test files.

## Store: sign-in, second look (9 Dec 2026)

- The /store sign-in says who it is for: mechanics and garages Fundi has checked.
- On a phone, the panel's three points show as short chips under the headline (all portals).
- In sample mode, a "Sample: use 0711 000 001" chip fills the number (each portal its own).
- A phone-number error gives the example, so the format hint under the box steps aside.
- "Run a parts shop?" at the foot opens the shop portal, so shop staff don't sign in to the
  wrong place.

No database change. 107 Flutter tests, 18 SQL test files.

## Store: part details, second look (9 Dec 2026)

- The add button (or the in-cart stepper) is pinned to the bottom of the part page, on phone and
  in the wide dialog, so it stays in sight while the buyer reads down.
- Wide dialog: pickup, delivery and paying, and the store's call and message buttons, sit under the
  photos instead of hiding at the bottom of the right column.
- The fit box puts "Check it fits my car" under the words, so the car names keep the full width.
- "Questions? Ask the store" shows the store's number, kept on one line.
- When the cart holds all the stock, the stepper says so ("All 2 in stock").
- Out of stock: the note now has call and message buttons for the store.

No database change. 106 Flutter tests, 18 SQL test files.

## Store: the store list, aisles and finding a store (9 Dec 2026)

- On wide screens every aisle is in view. The tiles size themselves to fill one row,
  or split into rows of even length on narrower screens. Before, the row ran off the
  right edge, which is hard to scroll with a mouse. Phones keep the swipeable row.
- "Find a store" has a clear (×) button.
- A store search with no match said "No stores yet · Fundi adds parts shops after
  checking them", which was wrong. It now says "No store matches "westlands"",
  explains that the box looks at store names and areas, and offers "Show every
  store" and "Search every store for a part".

No database change. 105 Flutter tests, 18 SQL test files.

## Store: the store page, no-match and search (9 Dec 2026)

- When nothing in a store matches, the page says what was searched ("No parts
  match "gearbox"") and offers one-tap ways out. Each button shows only when it
  applies: Clear the search, Show parts for any car, Every aisle. Under them sit
  the store's number and Call and text buttons, since the store may have the part
  without listing it.
- The store search box has a clear (×) button.
- On phones the cart bar's button reads "Review", so the part count, total and
  store name are no longer cut off. Wide screens keep "Review order".
- The store's number in About reads 0711 000 002, not +254711000002.

No database change. 104 Flutter tests, 18 SQL test files.

## Store: the cart, fresh prices and stock (8 Dec 2026)

- The cart keeps the price and stock from when a part went in. Opening the cart now
  asks the store for the latest of both. A yellow note lists what changed: a new
  price (old and new shown), fewer in stock (quantity lowered to match), or sold out
  (taken out of the cart). The totals and the Send button use the new prices. "Got
  it" closes the note.
- The store row in the cart shows the full name, the area and whether it delivers,
  instead of "One order goes to one store". "Add more" is a round + button on
  phones, so the name is no longer cut off.
- `PartListing.copyWith` takes a price.

No database change. 103 Flutter tests, 18 SQL test files.

## Store: My orders, second look (8 Dec 2026)

- Done orders (collected or cancelled) get "Order again" when My orders is opened
  from the parts stores. It puts the parts back in the cart, as many as the store
  still has, and opens that store. If some parts are out of stock, it says how many
  of them were added. If the cart already holds another store's parts, it says to
  send or empty it first.
- The page checks for news every 30 seconds and has a refresh button. The header
  says "This page updates by itself". Pull-down refresh never worked with a mouse.
- Status words say "store", not "shop": "Waiting for the store", "Confirmed by the
  store".
- Fixed a debug-only error. Refreshing My orders, and searching the store list,
  handed a Future back to setState, which debug builds reject. Release builds were
  not affected.

No database change. 102 Flutter tests, 18 SQL test files.

## Store: Order placed page, live (8 Dec 2026)

- The page checks with the store every 30 seconds while the order is open. When
  the store confirms, gets it ready, or hands it over, the banner and the "Where it
  stands" steps change without the buyer leaving. A small "Updates by itself" note
  says so.
- The banner speaks to the status: sent, confirmed, on the way or ready to collect
  (with where from), delivered or collected, or cancelled.
- "Cancel this order" sits on the page while the store has not confirmed. It asks
  first. A cancelled order shows a red "Cancelled. The store has been told." The
  receipt says "Nothing to pay".
- The help card changes with the status. The store's number reads the way people
  say it (0711 000 002, not +254711000002).
- Leaving the page hands back the latest state of the order.

No database change. 101 Flutter tests, 18 SQL test files.

## Store: Checkout, second look (8 Dec 2026)

- Picking delivery with no place no longer sends anything. The page scrolls to the
  "Where to deliver" box, puts the cursor in it and says "Say where to deliver, so
  the store can find you." The message clears as soon as the buyer types.
- On wide screens the order summary and Send button stay in view while the steps
  scroll.
- The summary says where the parts come from (pickup) or where they go (delivery).
- The pickup choice shows the store's opening hours when the store has set them.
- On phones, a line above Send says "Nothing to pay now. Pay the store when you
  collect" (or "when it arrives").
- "Remove" on a cart line is grey instead of red, since the bin on the stepper does
  the same thing.

No database change. 101 Flutter tests, 18 SQL test files.

## Store: the Orders page, cancelling (8 Dec 2026)

- Cancelling an order, or saying "can't supply" a new one, now asks first. The box
  names the buyer, lists the parts and says the order cannot be opened again. "Keep
  the order" backs out.
- The box has a tick for "Also mark these parts out of stock", on by default for a
  new order the shop can't supply. When ticked, those parts drop to 0 in stock, so
  the next buyer is not turned away too.
- Each step now shows a short message: confirmed (the buyer is told), ready or on
  the way, done with the amount counted as collected, or cancelled.
- The box is a fixed width on wide screens, so it doesn't stretch across the board.

No database change. 101 Flutter tests, 18 SQL test files.

## Store: Our parts, third look (8 Dec 2026)

- "Sold" became "Ordered" (tile, column, and "N ordered in 30 days" on phones). The
  numbers count every order not cancelled, collected or not, the same as Home's
  "ordered".
- A part with no photo shows an amber "Add photo" box instead of a faded stand-in photo
  that could pass for a real one.

No database change. 101 Flutter tests, 18 SQL test files.

## Store: the Home page (8 Dec 2026)

- Money that is ordered but not yet collected now says so: "KES 43,400 ordered" on the
  30-day orders tile and on the chart, next to "Collected, 7 days".
- All four number tiles open the matching tab (Collected and Orders now open Orders).
- The chart names its best day ("Best day today: KES 43,400 from 4 orders · 4 orders in
  14 days"), and each bar's tooltip gives the number of orders as well as the money.
- A latest order opens in full, instead of only switching to the Orders tab.
- "Parts in stock" says out of how many ("of 3 shown to buyers") when nothing is low.

No database change. 101 Flutter tests, 18 SQL test files.

## Store: the Storefront page (8 Dec 2026)

- Opening hours and the delivery fee get one-tap choices under the box: Mon–Sat
  8:00–18:00, Weekdays with Saturday half day, Every day 7:00–19:00; Free, KES 200, 300,
  500. The box can still be typed in, and the chip of the current answer is highlighted.
- The checklist lists only what is still missing ("Still to add"). Once all four are
  done it shrinks to one line instead of a crossed-out list.

No database change. 101 Flutter tests, 18 SQL test files.

## Store: the Customers page (8 Dec 2026)

- Phone: one dark summary card (sales in the last 30 days, then last 7 days, orders and
  buyers) replaces four tiles that filled the screen. Sorting is one "Spent most" menu
  beside the count, instead of chips running off the edge.
- A customer's panel adds when they first and last ordered and how often they order,
  "Waiting with you" for their open orders (each opens in full), and a nudge to call if
  they have gone quiet. The list is now headed "All orders".
- Fixed: the average per order counted orders not yet collected, while "Spent" counts
  only collected ones, so it came out too low. It now divides by collected orders, in the
  panel and in the table. The 30-day orders tile no longer shows that wrong average.

No database change. 101 Flutter tests, 18 SQL test files.

## Store: past orders open in full (8 Dec 2026)

- Orders, Done: filter chips All, Collected and Cancelled, each with a count. Every row
  opens the order in full (buyer, Call, how far it got, the parts, total and note): a
  window on a laptop, a sheet on a phone.
- Customers: each order in a customer's history opens the same way.
- The open-orders board, the buyer's My parts orders and the Customers list already had
  their redesign and are unchanged.

No database change. 101 Flutter tests, 18 SQL test files.

## Trade sign-in: the one-message screens (8 Dec 2026)

- "This number is not registered", "This number is not for the …" (wrong link), a paused
  shop or listing, and "Could not load" now share one card: an icon, a plain heading,
  what to do next, and a full-width button. Paused screens use the amber colour.
- Someone added to more than one business picks it from clearer cards.
- Reviewed and left as they are: the owner's rating card and sheet, Report a problem, and
  the Are you safe? sheet. They were already short and clear.

No database change. 101 Flutter tests, 18 SQL test files.

## Admin: parts shops and complaints (8 Dec 2026)

- Parts shops: a count line ("1 shop · 1 open · 0 paused"). Each shop shows initials,
  area, phone, its store link and an Open or Paused label. A paused shop says plainly that
  garages and mechanics cannot see it. People, Storefront and Pause sit in one row.
- Complaints: a count line ("1 to decide · 0 refunds to send · 0 closed"), with
  complaints that still need something listed first. Each one shows what the owner said
  and what the mechanic answered side by side with the decision panel on a wide screen,
  stacked on a phone. The label reads To decide, Upheld · refund to send, Upheld or Not
  upheld. A refund due says to send it on M-Pesa and then enter the code.

No database change. 101 Flutter tests, 18 SQL test files.

## Garage: the quote form (8 Dec 2026)

- Each line is a card with its number, the Labour, Part or Other choice, and a remove
  button. The quantity box reads "Qty", and a line of two or more shows the sum
  ("2 × KES 1,700 = KES 3,400").
- On a phone the total and Send stay pinned at the bottom while the lines scroll.
- On a wide screen the form sits beside "What the owner sees": the quote exactly as the
  owner will get it, updating as lines are filled in, with Send under it.

No database change. 101 Flutter tests, 18 SQL test files.

## Car owner: mechanic profile fixed, browse polish (8 Dec 2026)

- **Bug fixed:** a mechanic's profile showed only the Call button and an
  empty page, on phones and laptops. The call bar stretched to the full
  screen height and left the profile no room. The bar now takes only the
  button's height, and a test checks the profile is on screen.
- **Profile redone:** a dark header with the photo or icon, name, comes to
  you or garage, area and distance, whether they are free, "ID checked" and
  the rating ("New on Fundi" before the first review). Facts as cards: the
  fee and what it covers, how far they come (or "You drive to the garage"),
  makes, reviews. "What our team checked" lists each check with what it
  means, and says checking is not a guarantee of the work. On a laptop: two
  columns, with Call under the header.
- **Browse:** each card shows the rating (★ 4.7 (38)) or "New on Fundi". A
  **Free now** filter; a line under the filters ("5 checked mechanics · 3
  free now · nearest first"). If nobody is free, it says so and offers
  Show everyone.
- Find, match, waiting and status screens were reviewed and kept as they
  are: they are already short and clear, and owners get no new steps.

No database change. 101 Flutter tests, 18 SQL test files.

## Store parts on quotes, ordered for the job (7 Dec 2026)

Joins jobs and the stores. Writing a quote, the mechanic taps **Add a part from a
store**: a search across every checked store, nearest first, starting from the car's
make when the owner gave it. The part goes on a Part line at the store's price, which
the mechanic can change; the line keeps which store part it is. The owner sees
**From a checked parts store** under that line. Once the owner approves, the job shows
**Order the store parts for this job**: a cart already filled (one store per order),
straight to checkout, and the order is tied to the job; the job then lists what was
ordered and where it stands. Rules in the database (`20261129000000_quote_parts.sql`,
own SQL test `quote_parts_test.sql`; applied live 7 Dec 2026): a store part only on a Part line and only from an
open store; an order for a job only for one this garage or mechanic has taken.
Also fixed: a mechanic's job screen now re-checks the quote on opening and every 30
seconds, so an owner's approval shows without restarting the app.
85 Flutter tests, 17 SQL test files.

## Parts stores: a storefront and a store admin for every shop (7 Dec 2026)

The admin adds a parts shop as before; it becomes a **store** with its own address made
from its name (`/store/kirinyaga-road-spares`, unique, never reused). Research (Shopify
and BigCommerce automotive guides, Baymard B2B): shop by vehicle first, part numbers,
fast search, and quick reordering, since trade buyers buy the same parts again and again;
a seller portal that runs the whole store.
- **Who can shop:** only people at approved garages and mobile mechanics, and admins.
  Parts shop staff now see their own store only (not other shops' catalogues or prices).
  Car owners never see any of it. Enforced in the database (`is_buyer()`).
- **Customer end** (`/store`, new portal; also **Stores** from the garage portal's parts
  search): every store, nearest first, with a search across all of them to compare
  prices. **One store:** header (about, hours, pickup place, delivery and fee, Call and
  WhatsApp), **Which car is it for?** (make, model, year: only parts that fit show, with a
  "Fits your Toyota" tag; parts for all makes always show; kept for the visit, not saved
  yet), search, **aisles** with counts, sort (popular, price, newest), **Order again**
  from past orders here, part cards with stock ("Only 2 left", out of stock shown last),
  add and +/− in place, a cart bar, part details. **Checkout:** steppers, **pickup or
  delivery** (only where the store delivers, a place is required, its fee added), note,
  which garage is buying, totals, "pay the store" (M-Pesa in the app later), then the
  order number and its steps (delivery: On the way, Delivered). One store per order.
- **Store admin** (`/parts`): Orders and Our parts as before, plus **aisles** on parts,
  search and aisle filter, **one-tap stock +/−**; **Customers** (sales 7 and 30 days,
  orders, customers, each buyer with orders, spend, last order, Call/WhatsApp);
  **Storefront** (its address, See it as buyers do, Copy link, Share on WhatsApp; the
  owner edits about, hours, pickup, delivery on/off, fee up to KES 5,000, delivery note;
  workers can see but not change).
- **Fundi admin:** Parts shops shows each store's address and a Storefront button.
Database: `20261128000000_stores.sql`, own SQL test `stores_test.sql`; applied live 7 Dec 2026
and checked there (no shops yet, so nothing existing changed). 84 Flutter tests,
16 SQL test files. Not done yet: photos per part beyond one, saved cars per garage,
paying in the app (needs the IntaSend keys), delivery tracking beyond the status.

## Admin console, second pass (7 Dec 2026)

Studied the Realtime Estates admin (cherotwokibet/realtor-platform, apps/admin) and took
what works there, keeping what Fundi already did better (the Needs you queue, one search
across everything, detail beside the list, visible tabs on phones):
- **Audit log** (`20261127000000_admin_audit.sql`, own SQL test `admin_audit_test.sql`):
  written by database triggers on listings, checks, documents, people, shops, complaints
  and refunds, so nothing can skip it; nobody can write, edit or delete it; admins read it
  through `admin_activity()`. **Pausing a listing needs a reason**, kept in the log.
  New **Activity** section (sidebar, Insights; phone, More) with filters and pages, a
  **History** tab on every listing, and **Recent activity** on the overview.
- **Overview:** tiles open the list behind them already filtered (Live, Waiting,
  requests, complaints); "Requests today" replaced the parts-shop tile; a 14-day
  **Requests per day** chart (sent and taken, `admin_requests_by_day()`).
- **Each section has its own address:** /admin/mechanics?status=pending,
  /admin/requests, /admin/activity... A bookmark or refresh opens the same place.
  (The browser Back button does not move between sections yet.)
- **Call and WhatsApp** beside every number (listing, team, requests, complaints).
- **Careful actions** ask why and keep the dialog open until the server answers.
- **Pages:** first, previous, next, last, "51–100 of 1,243 · Page 2 of 25"; rows stay
  on screen, dimmed, while the next page loads.
- **Navigation:** the signed-in number and Sign out at the foot of the sidebar; on
  phones four tabs (Overview, Mechanics, Requests, Complaints) and More (Parts shops,
  Activity, Parts catalogue, who is signed in).
Audit migration applied live 7 Dec 2026 and checked there. Deploy the app with it: the
old app cannot pause a listing now (no reason box).
Not taken: staff roles (owner, manager, field agent) — worth doing once more than a
couple of people run the console; the DPA data-request page — before launch.
80 Flutter tests, 15 SQL test files.

## Mechanics & garages rebuilt for 1,000+ (30 Nov 2026)

Modelled on Shopify's product list and Stripe Connect's accounts list (tabs with
counts, filters above a dense table, a detail pane, pages), and on Bolt and Uber's fleet
portals (an owner with drivers under them, like a garage with its people).
- **Directory:** status tabs with counts (Waiting, Live, Paused, All); search by name,
  phone in any form, area, or the name or number of anyone on a team; filters for
  garages or mobile, area, "ID not checked"; sort (newest, waiting longest, name, best
  rated). 50 a page, "1–50 of 1,243". All done on the server, so it stays quick: about
  10 ms a page with 5,000 listings in the test database.
- **Laptop:** table (name, team, available now, jobs and rating, status, checks), the
  chosen listing open beside it. **Phone:** cards, filters in a sheet, a tap opens the
  listing on its own page, which closes after approving or pausing.
- **One listing:** a header (now, jobs done, rating, team) and two tabs: Checks &
  documents (as before) and Team.
- **Garages and their mechanics:** a garage has people who sign in (owner and helpers,
  who all see its jobs) and can have mobile mechanics who work with it. A mobile
  mechanic keeps their own listing and can be linked to one garage (`providers.garage_id`,
  there since the first migration). The garage's Team tab lists both; the mechanic's
  Team tab shows the garage with a Change button (search and pick, or "On their own").
- **Add form:** four numbered sections (what, what owners see, who signs in, where),
  type as two cards, car makes as chips, a garage's helpers added in the same form, a
  mobile mechanic's garage picked in the same form. On laptops a live preview of what
  owners will see and what happens next sits beside it.
- The overview, sidebar counts and search no longer load every listing; they use
  counts and a server search (with a fallback while the migration is not applied).
Database: `20261126000000_admin_directory.sql` (`admin_directory`, `admin_directory_counts`,
`admin_link_garage`, a guard on `garage_id`), own SQL test `admin_directory_test.sql`.
Applied live 30 Nov 2026 and checked there (admin sees the 4 live listings, non-admins refused).
77 Flutter tests, 14 SQL test files.

## Unanswered requests sent on by the server (30 Nov 2026)

`20261125000000_server_no_answer.sql` (own SQL test `server_no_answer_test.sql`): every
minute the server sends on any request a mechanic has not answered in 5 minutes, to the
next best free mechanic, with the usual text to them. Same rules as the owner's waiting
screen (at most 3 re-sends, stays put when nobody else fits, last 24 hours only), which
still works and now uses the same function. This closes the gap where a request sat
with a silent mechanic once the owner closed the app. Runs with pg_cron (switched on by
the migration; job `fundi-resend-unanswered`). Applied live 30 Nov 2026; the job runs every minute and its runs succeed. 13 SQL test files.

## Trade sign-in redesigned (25 Nov 2026)

The sign-in for /admin, /garage and /parts (owners never see it). Laptop: a forest panel
with what the portal is for, the form beside it. Phone: a short forest header, then the
form. Phone number with a fixed KE +254 in front (0712…, 712… and +254712… all work);
Enter sends. Then "Check your phone" with the number spelled out, one large code box
(not six split boxes, which are harder with screen readers and code autofill), sign-in
as soon as 6 digits are in, "Use a different number", and a new code after 30 seconds.
Errors show at the field. Same rules as before; no extra steps.

## Admin: live requests, side by side, search (24 Nov 2026)

The three admin pieces left over from the design are built:
- **Live requests** (sidebar under Work; Requests tab on phones). Every open request
  plus the last 7 days, refreshed every 30 seconds, stuck ones first. Filters: Open,
  Stuck (nobody has it, or no answer for 5 minutes), Last 7 days. Laptop: a table with
  the chosen request open beside it (what the owner said, area, car, price, the
  mechanic with a Call button, the owner's number if they gave one, any complaint with
  a button to Complaints). Phone: cards, a tap opens the request on its own page.
  The overview shows the table on laptops and a "requests need a look" task everywhere.
- **Side by side** on Mechanics & garages (laptop): the queue on the left with
  "x of y" checks, the chosen listing open on the right with documents and checks.
- **Search** (top right on laptops, magnifier on phones): names, areas, phone numbers
  in any form (0712…, +254712…, last 4 digits) and request references, across
  mechanics and garages (any status), parts shops and requests. A tap opens the item.
Database: `20261124000000_admin_requests.sql` adds `admin_requests(days)`, admins only,
read only, with the stage worked out on the server clock; own SQL test
`admin_requests_test.sql`. Applied live on 25 Nov 2026 (from the SQL editor, so it is
not in the migration history); checked there: admins only, signed-out and non-admins
refused. Deployed to fundi-test.netlify.app the same day. 73 Flutter tests, twelve SQL
test files.
Built in a cloud session: Flutter there is newer and flags `material.dart` as
deprecated in every file (info only, not from this change).

## Portal redesign (20 Nov 2026, night)

The owner found the screens plain and hard to use, so every portal was redesigned
first: https://claude.ai/artifact/5SCfdYUeDtJ7zazmkbgevw (12 screens, research notes
in the chat). Order agreed: admin console first, then the owner app, garage and parts.

**Admin console rebuilt** (`lib/ui/admin_screen.dart`, `lib/ui/admin_overview.dart`):
- Laptop (1000 px and up): forest sidebar with counts on Mechanics & garages and
  Complaints; Parts catalogue and Sign out in it. Phone: tabs along the bottom.
- Opens on **Overview**: four number tiles (verified and live out of 90, waiting for
  checks, parts shops open, open complaints and refunds due) and a **Needs you** list
  whose buttons jump to the right section.
- Lists have a filter and the add button in one row, cards show initials and
  "x of y checks", and empty lists say what will appear there.
Live requests, side-by-side view and search were added on 24 Nov (see above).

**Owner app restyled** (same flows and rules, no new steps):
- Home: a live "N checked mechanics free near you" pill in the hero (from the nearby
  list, only those marked Available), the safety tile says "Emergency numbers first",
  and on phones a row of three trust cards (ID-checked, Price first, We step in).
- My repair: a mechanic card (initials, name, ID checked, state in words) replaces the
  big round badge; once accepted, four steps show where the job is (sent, taken,
  price, approve and done).
- Quote: each line has its kind above it, a bold total, "Nothing is done until you
  approve", and full-width Approve (lime) and Decline buttons. Mechanics see the
  same line style.
Left out on purpose: the map and arrival time (no mechanic location is collected),
paying through Fundi (M-Pesa not built), and a bottom tab bar (the My repair button
in the header already does this without adding a step).

**Garage portal rebuilt (21 Nov 2026)** (same rules, `lib/ui/garage_screen.dart`
replaces the old inbox screen):
- Phone: a Today screen. A forest card on top with the name, Verified, and an
  Available / Busy / Offline switch ("Keep me on for 4 more hours" when available).
  New requests show right there with the owner's note, voice note and photo, and
  Take the job / Pass. Taken jobs are listed under Your jobs with where each stands
  (Write the price, Price sent, Approved, Done). Order spare parts sits below.
- One job: four-step bar (Taken, Price sent, Approved, Done), call the owner, what
  the owner said, any complaint and the one reply, Your price, and Job done.
- Laptop (1000 px and wider): availability on the left and a job board with five
  columns: New requests, Write the price, Waiting for owner, Working, Done, plus
  the money waiting for owners and approved.
Left out on purpose: the answer countdown and "Arrived" step (not tracked yet),
team members per job (garages have no staff assignment yet), and a bottom tab bar.

**Parts portal rebuilt (21 Nov 2026)** (same rules and order steps):
- Shop, phone: orders grouped as New not confirmed, Getting ready, Ready for pickup,
  then Running low (active parts with 2 or fewer left) and Done recently. Each order
  card has the buyer, a call button, the lines with amounts, the total, and one big
  next step (Confirm order, Ready to collect, Mark collected) plus "Can't supply it".
  Bottom bar: Orders (with a count) and Our parts.
- Shop, laptop (1000 px and wider): forest sidebar, four numbers (new, to get ready,
  waiting for pickup, collected in the last 7 days), the three order columns, and
  Running low and Done recently on the right.
- Our parts: one list with stock and Hidden tags and a "List a part" button.
- Mechanic's parts search: white search fields, quick buttons (Brakes, Filters,
  Battery, Oil), cards with price and stock, and a forest order bar at the bottom.
Left out on purpose: a pickup time choice on confirm (no field for it yet), car
chips saved per mechanic, and the shop workers and details pages (our team runs those).
68 Flutter tests.

## Separate portal links (20 Nov 2026, evening)

Each kind of user has its own link on the same site (one Flutter build):
- `/` car owners. The home screen no longer has a trade link.
- `/admin` the Fundi team: admin console (mechanics, shops, complaints, parts view).
- `/garage` mechanics and garages: listing, availability, inbox, quotes, ordering parts.
- `/parts` parts shops: listings and incoming orders (the seller side of the marketplace).
A portal only opens its own screens. A number signed in on the wrong link gets
"This number is not for the …" and a button to the portal(s) it belongs to.
`netlify.toml` rewrites every path to `index.html`; the app uses path URLs
(`usePathUrlStrategy`); the first screen is a named route so the path stays in the address bar. 61 Flutter tests. Not yet deployed to fundi-test.netlify.app.

## State of the build (20 Nov 2026, later)

Every migration up to and including `20261122000000_complaints_refunds.sql` is applied
live (20 Nov). Job done and reviews turned out not to be live yet; it was applied the same
day, just before complaints. Several earlier migrations were run from the SQL editor, so
the live migration history does not list them; check for the objects, not the history.
Supabase grants every new table to `anon` and `authenticated` by default, which the local
test stub does not copy: a migration that limits columns must `revoke all` first.

**Complaints and refunds** (`20261122000000_complaints_refunds.sql`, own SQL test
`complaints_test.sql`). Applied live; access checked there (no table-level grants, no
access to the refund number). The whole journey (request, take, quote, approve, done,
complaint with refund, one reply, admin decision, refund paid, payout hold and release,
texts) passed on the live database on 21 Nov 2026 with `supabase/checks/live_complaint_journey.sql`,
which rolls itself back. Not yet tapped through in the live app with real phones.
- The owner taps "Report a problem" on My repair while a job is under way, or
  "Problem with the work by …?" on the home screen for 14 days after it is done. They say
  what went wrong in their own words; nothing else to pick. Once per job.
- "I want my money back" also asks for an M-Pesa number (owners are guests with no number
  on file). Only admins can read it; the mechanic and even the owner's own reads cannot.
- The mechanic sees the complaint on the job in their inbox, gets a text, and can answer once.
- Admins decide on a new Complaints tab: upheld or not, with a note both sides read. A refund
  needs an upheld complaint and is capped at what the job cost (approved quotes plus the
  call-out fee). Paying in the app is not built, so the admin sends the refund by M-Pesa and
  enters the code; the refund then shows as paid. The owner gets a text on their refund number.
- `job_payout_on_hold(request)` is true while a complaint is open or a refund is due. The
  M-Pesa step must check it before releasing held money to a mechanic.
56 Flutter tests, eleven SQL test files.

Next: M-Pesa through IntaSend once the sandbox keys arrive. Keys go into Supabase secrets
(Edge Function), never into the repo or `--dart-define`.

## State of the build (20 Nov 2026)

All migrations up to `20261120030000_sms_alerts.sql` are applied live (checked 20 Nov).
Branch `feature/admin-onboarding-parts` is on GitHub as PR #2; GitHub Actions (`ci.yml`)
runs the Flutter tests and the SQL rule tests on every push and passed on the PR.

Phase 2 started: **itemised quotes** (`20261121000000_quotes.sql`, own SQL test). On a job
they took, the mechanic sends lines of labour, parts and other costs; the owner sees them on
My repair and taps Approve or Decline, no sign-up. A new quote replaces one not yet answered;
extra work after approval is a new quote. The mechanic gets a text when the owner answers.
Quotes migration applied live (20 Nov).

**Job done and reviews** (`20261121010000_job_done_reviews.sql`, own SQL test): the mechanic
taps "Job done" (or the owner taps "The work is done"); the owner's home screen then asks
"How did they do?" — one tap on 1–5 stars, optional comment, skippable. One rating per job,
within 14 days; the listing's rating is worked out only from these. **Not yet applied live.**
51 Flutter tests, ten SQL test files.

## State of the build (19 Nov 2026, night)

Night of 19 Nov, three more migrations on the same branch:
- `20261120010000_pin_search_path.sql` (security advisor fix) — **applied live**.
- `20261120020000_request_limits_and_no_answer.sql` — per account at most 2 open requests and
  6 a day; a mechanic with 5 waiting gets no more; after 5 minutes with no answer the owner's
  waiting screen has the request sent on to the next free mechanic (server checks the time).
- `20261120030000_sms_alerts.sql` — texts queued in `sms_outbox` for: a mechanic getting a
  request, a shop getting an order, a buyer's order confirmed / ready / cancelled. Not sent
  yet; testers see them on the test codes page under "Text alerts".
All three are applied live (20 Nov). 46 Flutter tests and eight SQL test files pass.


Re-matching (migration `20261120000000_rematch_on_pass.sql`, own SQL test): a passed-on
request goes to the next best free mechanic by itself, up to three times; the owner's
waiting screen says who has it now. Parts: several parts from one shop in one order, and
the shop's Orders tab refreshes every 30 seconds with a count of new orders. 44 Flutter
tests and six SQL test files pass. Same branch, `feature/admin-onboarding-parts`.


Admin-only onboarding and the parts marketplace (19 Nov, branch `feature/admin-onboarding-parts`):
admin adds mechanics, garages and parts shops and their people; the listing application form
is gone; shops list parts and handle orders; mechanics search, call and order. Migration
`20261119000000_admin_onboarding_parts.sql` with its own SQL test file; 41 Flutter tests pass.
**Neither the 19 Nov nor the 20 Nov migration is applied to the live Supabase project yet.** Not tested against real Supabase or on a phone.

Built and covered by tests, on sample data:
owner home, browse, tap to call, mechanic profile, find-me best match with optional photo
and voice note, phone sign-in for trade people, admin onboarding, document upload,
availability switch, admin console, mechanic inbox (note, photo, voice note, take or pass),
parts search, ordering and shop order handling.

Owner app redesign (12 Nov): forest green and lime look, main button low on the screen,
confirm before a request is sent, waiting screen, My repair, safety sheet with emergency
numbers. Responsive: one column on phones, two columns from 900 px wide (13 Nov).
Rules are in `docs/DESIGN.md`; the proposal with research is at
https://claude.ai/artifact/SngcAzUst8vE8KrQKrBQrU. Mechanic and admin screens took the new
colours but not new layouts.

Database: nine migrations in `supabase/migrations/`. The access rules are tested on a
local Postgres with a stand-in for Supabase auth and storage: `supabase/tests/run.sh`
(five SQL test files: admin onboarding and parts, inbox rules, mock SMS, owner request
status, test codes link).

**Supabase project:** `lfgpmngtlypwyvpqytrz` (Frankfurt, free plan), URL
`https://lfgpmngtlypwyvpqytrz.supabase.co`. All eight migrations applied by 13 Nov 2026 and
the access rules checked in the live database. It holds test data only: one admin and one test mechanic (Kowino Mechs). Anonymous sign-ins are on. Phone sign-in uses a development-only mock
(`mock_send_sms`): codes are stored in `dev_sms_outbox`, not sent. Testers read them at
`<site>/?testcodes=<key>` (development only; the key is not in the repo). Switch both off
before launch.

**Web hosting for testing:** Netlify, published from the owner's PC with
`dart run tool/deploy_web.dart` (settings in `deploy.env`, not in git). The public key is passed
with `--dart-define`; it is not stored in the repo.

**Proven on the live project (11 Nov, web):** anonymous and phone sign-in, listing
application, document upload to private storage, admin approval.

**Not yet proven:** the redesigned owner flow and the inbox against the live project
(request with photo and voice note, accept, waiting screen), signed links for files,
voice-note playback on a real phone, any Android or iOS build, and real owners using it
outdoors.

**Known gaps:** Owners give no phone number, so the mechanic waits for the
owner's call.

**Parts marketplace gaps:** no in-app payment or delivery. SMS alerts are queued but nothing
sends them until a real SMS provider is connected (an Edge Function reading `sms_outbox`).

**Next build items:** apply the job-done/reviews migration live, M-Pesa payments (needs IntaSend sandbox keys), connect an SMS provider for sign-in codes and alerts, and onboard the first real
garage and parts shop through the admin console; test the owner flow with five car owners on their own phones; then
Phase 2, starting with owner phone sign-in and quotes.

**Waiting on the owner of the project:** in Supabase, turn on phone sign-in and the mock
SMS hook (development only; a real SMS provider before launch), and make the first admin; pick the brand name
and package ID, test on a real Android phone, run the owner and mechanic interviews,
choose launch zones, register with the Data Protection Commissioner.

## Where things live

- Code: this repository. Setup steps are in `README.md`.
- Implementation plan: https://claude.ai/artifact/Hvbn4bXyzvgFsQaX8XJn7q
- Progress dashboard: https://claude.ai/artifact/7RE9zYSX2GfwGLNPW1inWW
- Local folder: `C:\Users\bcherotwo\StudioProjects\fundi`
