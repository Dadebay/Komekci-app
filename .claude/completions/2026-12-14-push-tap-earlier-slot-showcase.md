# Push tap routing + earlier-slot showcase

- Client push tap: `_openClientPushIfReady` (komekci_app_widget.dart). Push with `waitlist_id`/`waitlist_offer_id` → `EarlierSlotOfferScreen`; any other client push → `ClientHome(initialTab: 2)` (bookings).
- `EarlierSlotOfferScreen`: freed slot glows + "Boşady" badge, bouncing arrow, own booking has a tick; after 5 s a dialog asks to move (yes → accept, no → decline).
- Turkmen texts: "Haýyş kabul edildi" → "Haýyşyňyz tassyklandy", wrong "yzy süýşürmek" → "şol wagta geçirmek".
- Push titles/bodies themselves come from the backend (not in this repo).
- Tests: 16 failures existed before this change too (same count).
