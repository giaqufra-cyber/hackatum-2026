# TODO — Lukas (frontend)

Do them in this order. Tick `[x]` when done and push.
Deadlines: MVP end-to-end **Sat 22:00** · feature freeze **Sun 06:00**.

## Now: real trees on the Munich map
1. [ ] **Finish real trees on the map.** Dots/icons on the map, 3D only on the tree page (20 MB models will kill the map).
   *Done when:* panning across Munich stays smooth.
2. [ ] **Use Dominik's low-poly models** as soon as `GET /trees/<id>/model` serves them.
3. [ ] **Remove the fake hex-grid trees** (`selectRatschTrees`) once real trees cover the demo district.

## Quick fixes (10 min each)
4. [ ] **Remove beer:** `ThingItem.beer` in `models.dart`, kiosk items + seeded gift in `store.dart`, `widget_test.dart`.
5. [ ] **Map browsable from anywhere.** Distance only blocks *Find* and *Care*, not opening a tree.

## Then: the experience
6. [ ] **"Find the gift" screen:** within 15 m → "something rustles"; walk around the tree, phone vibrates stronger on the right side (compass), shake → note opens. Web/demo: tap the leaves, one of 5 hides it.
7. [ ] **My tree:** each user sees their own stylised tree. Stages: bare → leaves → blossoms → ornaments → lights. Your ornaments in your colour. Rain/snow/autumn from real weather.
8. [ ] **Care tip card:** "Stina is fine, no water needed. Today: check the leaves." / "Young lime 80 m away needs 100 L. Your share: one 10 L bucket."
9. [ ] **Hook to backend** (gifts, find, redeem) when Dominik ships them. Keep a hidden "offline demo" switch.
10. [ ] **Projector view:** big tree that gets ornaments live while judges add notes.
11. [ ] **Rename** the app when the name is final.
