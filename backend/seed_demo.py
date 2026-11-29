"""Demo data that makes the app look alive: neighbours around the TUM campus
in Garching and in Munich's city centre who adopted trees there, notes and
care actions, prepaid Brezn/coffee/beer from the partner shops near the
city trees, personal messages and something the trees remember.

`flask seed-demo` adds it (once); `flask seed-demo --reset` removes the demo
users with everything they wrote and adds it again. Times are relative to
now, so the data always looks recent. Every demo user's password is
DEMO_PASSWORD.

On top of these hand-written neighbours, `_neighbours` adds more all over
town (one tree in each of many districts, and a few more in Garching), with
notes, care actions, things prepaid at the nearest partner shop (shops.py;
the StuCafés in Garching) and messages; always the same ones.
"""

import random
from datetime import datetime, timedelta, timezone

from db import (Claim, Gift, Message, NoteNotification, NoteRead, Notification, Tree,
                TreeMemory, TreePost, User, UserProfile, db)
from gifts import ITEM_PRICES_CENTS, _new_code
from shops import nearest

DEMO_PASSWORD = "baum1234"

# Garching: trees around the TUM campus (Forschungszentrum)
LINDEN_CAMPUS, ASH_CAMPUS, CHESTNUT_CAMPUS, BEECH_CAMPUS = 1502, 1505, 1509, 1507
# City centre: by Marienplatz (Bäckerei Kornblume, s18), Altstadt plane tree
# (Bäckerei Roggenkorn, s11), Gärtnerplatz, Lehel ginkgo (Kiosk Glückskeks, s16)
ROBINIA_MARIENPLATZ, PLANE_ALTSTADT, LINDEN_GAERTNERPLATZ, GINKGO_LEHEL = 394, 1404, 1335, 878

# username → (adopted tree, adopted how many days ago)
USERS = {
    # Garching
    "Lukas": (LINDEN_CAMPUS, 40),
    "Mira": (LINDEN_CAMPUS, 25),
    "Jonas": (LINDEN_CAMPUS, 9),
    "Aylin": (ASH_CAMPUS, 18),
    "Felix": (CHESTNUT_CAMPUS, 4),
    # City centre
    "Anna": (ROBINIA_MARIENPLATZ, 60),
    "Tobias": (ROBINIA_MARIENPLATZ, 33),
    "Sarah": (ROBINIA_MARIENPLATZ, 12),
    "Kemal": (PLANE_ALTSTADT, 21),
    "Julia": (PLANE_ALTSTADT, 7),
    "Theo": (LINDEN_GAERTNERPLATZ, 15),
}

# (tree, author, hours ago, note, extra fields)
GIFTS = [
    # Garching
    (LINDEN_CAMPUS, "Lukas", 30, "Servus from the Mensa queue! Whoever reads this: the "
     "Kässpatzn are back on Thursday.", {}),
    (LINDEN_CAMPUS, "Mira", 72, "The bench under this linden is the best spot to survive "
     "exam season. Bring a blanket.", {"pinned": True}),
    (LINDEN_CAMPUS, "Jonas", 20, "Two cans of water from the institute kitchen. It was "
     "thirsty after the dry week.", {"tier": "time", "care": "water", "has_photo": True}),
    (LINDEN_CAMPUS, "Aylin", 5, "Good luck to everyone with a deadline this week. "
     "You've got this!", {"anonymous": True}),
    (LINDEN_CAMPUS, "Mira", 1, "A coffee from the StuCafé for the next exam survivor.",
     {"tier": "thing", "item": "coffee", "shop_id": "stucafe-mensa"}),
    (ASH_CAMPUS, "Aylin", 10, "Spotted a red squirrel up in this ash this morning!", {}),
    (ASH_CAMPUS, "Felix", 3, "The bin next to the bike racks is overflowing again.",
     {"tier": "time", "report": "fullBin"}),
    (CHESTNUT_CAMPUS, "Felix", 50, "First week at TUM and this chestnut already feels "
     "like home.", {}),
    (CHESTNUT_CAMPUS, "Lukas", 26, "Cleared the leaves and a few bottle caps out of the "
     "tree pit.", {"tier": "time", "care": "cleanPit", "has_photo": True}),
    (BEECH_CAMPUS, "Mira", 90, "Quiet tree, good thoughts. A little hello for the next "
     "person who stops here.", {}),
    # City centre
    (ROBINIA_MARIENPLATZ, "Anna", 6, "A fresh Brezn on me. Enjoy it on the Marienplatz "
     "steps!", {"tier": "thing", "item": "brezn", "shop_id": "s18"}),
    (ROBINIA_MARIENPLATZ, "Tobias", 2, "For whoever needs a coffee before the U-Bahn. "
     "Have a good day!", {"tier": "thing", "item": "coffee", "shop_id": "s18"}),
    (ROBINIA_MARIENPLATZ, "Sarah", 26, "Pay it forward.",
     {"tier": "thing", "item": "coffee", "shop_id": "s18", "anonymous": True}),
    (ROBINIA_MARIENPLATZ, "Sarah", 8, "Watched the Glockenspiel with my niece today. "
     "She danced the whole time.", {}),
    (ROBINIA_MARIENPLATZ, "Tobias", 120, "Reminder: Viktualienmarkt closes at 8. This "
     "tree is open 24/7.", {"pinned": True}),
    (PLANE_ALTSTADT, "Kemal", 12, "Long day? Here's a Brezn. Pass the kindness on.",
     {"tier": "thing", "item": "brezn", "shop_id": "s11"}),
    (PLANE_ALTSTADT, "Julia", 28, "Lunch break under this plane tree is the best part of "
     "my day.", {}),
    (PLANE_ALTSTADT, "Julia", 50, "Gave it a good drink before the sunny days came back.",
     {"tier": "time", "care": "water", "has_photo": True}),
    (LINDEN_GAERTNERPLATZ, "Theo", 16, "Gärtnerplatz in autumn is unbeatable. Say hi to "
     "the fountain for me.", {}),
    (LINDEN_GAERTNERPLATZ, "Theo", 40, "A low branch got snapped, maybe by a delivery "
     "truck.", {"tier": "time", "report": "damage"}),
    (GINKGO_LEHEL, "Tobias", 4, "Feierabendbier for the next person. Prost!",
     {"tier": "thing", "item": "beer", "shop_id": "s16"}),
    (GINKGO_LEHEL, "Anna", 30, "Cold water for a warm walk along the Isar.",
     {"tier": "thing", "item": "water", "shop_id": "s16"}),
    (GINKGO_LEHEL, "Kemal", 60, "Best ginkgo in town. It turns gold any day now.", {}),
]

# A Brezn anna hung last week that julia took and picked up at the bakery
TAKEN = (ROBINIA_MARIENPLATZ, "Anna", "Julia", 4 * 24, "Brezn for the first person who "
         "smiles at this tree today.", {"tier": "thing", "item": "brezn", "shop_id": "s18"})

# (tree, from, to, hours ago, text): personal messages, still unread
MESSAGES = [
    (LINDEN_CAMPUS, "Jonas", "Lukas", 2, "Are you at the Mensa at 12? Lunch under our "
     "tree?"),
    (LINDEN_CAMPUS, "Mira", "Jonas", 18, "Thanks for watering it! I owe you a coffee."),
    (ROBINIA_MARIENPLATZ, "Tobias", "Anna", 5, "Your Brezn note made my morning, thank "
     "you!"),
    (ROBINIA_MARIENPLATZ, "Sarah", "Anna", 1, "The Christkindlmarkt opens soon. Shall we "
     "meet at the tree?"),
    (PLANE_ALTSTADT, "Julia", "Kemal", 4, "Fingers crossed for the flat viewing "
     "tomorrow!"),
]

# (tree, user, hours ago, summary, mood): what the trees remember (the other
# adopters get a nudge to write kind words for a day)
MEMORIES = [
    (LINDEN_CAMPUS, "Mira", 3, "passed her thesis defense", "positive"),
    (PLANE_ALTSTADT, "Kemal", 6, "stressed about the flat hunt", "negative"),
]

# What the trees learned their neighbours enjoy (tree_profiles.py)
PROFILES = {
    "Lukas": ["board games", "cooking", "free on friday evenings"],
    "Mira": ["board games", "running", "baking"],
    "Jonas": ["football", "board games", "coffee"],
    "Aylin": ["photography", "birdwatching", "hiking"],
    "Felix": ["guitar", "hiking", "photography"],
    "Anna": ["christmas markets", "baking", "free on weekends"],
    "Tobias": ["jazz concerts", "christmas markets", "cycling"],
    "Sarah": ["christmas markets", "ice skating", "kids activities"],
    "Kemal": ["chess", "cooking", "cycling"],
    "Julia": ["cycling", "yoga", "chess"],
    "Theo": ["painting", "flea markets"],
}

# (tree, hours ago, activity, post): what the trees suggested to them
TREE_POSTS = [
    (ROBINIA_MARIENPLATZ, 20, "a stroll over the Christkindlmarkt",
     "I think some of you might enjoy a stroll over the Christkindlmarkt together. "
     "Maybe you could meet up under my branches on Saturday afternoon?"),
    (LINDEN_CAMPUS, 30, "a board game evening",
     "I think some of you might enjoy a board game evening. Maybe you could meet up "
     "on Friday after the lectures, the Mensa has tables to spare?"),
]
INTEREST_POOL = ["running", "board games", "cooking", "cycling", "jazz concerts", "yoga",
                 "photography", "hiking", "baking", "chess", "gardening", "reading",
                 "football", "flea markets", "swimming in the isar", "free on weekends"]

# Notes older than this were already read by the other adopters
READ_AFTER_H = 48


def _now():
    return datetime.now(timezone.utc).replace(tzinfo=None)  # naive UTC, as SQLite stores it


def _demo_names():
    return [*USERS, *NEIGHBOUR_NAMES]


def seeded():
    return User.query.filter(User.username.in_(_demo_names())).count() > 0


def reset():
    """Removes the demo users with their gifts (and claims on them), messages,
    memories and notifications."""
    users = User.query.filter(User.username.in_(_demo_names())).all()
    ids = [u.id for u in users]
    for gift in Gift.query.filter(Gift.author_id.in_(ids)).all():
        db.session.delete(gift)
    # The trees' suggestions to them
    TreePost.query.filter(TreePost.tree_id.in_([t for t, *_ in TREE_POSTS])).delete()
    for user in users:
        db.session.delete(user)
    db.session.commit()


def seed():
    """Adds the demo data. Returns a short summary."""
    missing = [t for t in {t for t, _ in USERS.values()} | {g[0] for g in GIFTS}
               if db.session.get(Tree, t) is None]
    if missing:
        raise RuntimeError(f"Trees missing in this database: {sorted(missing)}")
    now = _now()
    users = {}
    for name, (tree_id, days) in USERS.items():
        user = User(username=name, adopted_tree_id=tree_id,
                    created_at=now - timedelta(days=days, hours=2),
                    adopted_at=now - timedelta(days=days))
        user.set_password(DEMO_PASSWORD)
        users[name] = user
    db.session.add_all(users.values())
    db.session.flush()

    def adopters(tree_id):
        return [u for u in users.values() if u.adopted_tree_id == tree_id]

    def gift(tree_id, author, hours, note, extra):
        fields = {"tier": "words", **extra}
        if fields["tier"] == "thing":
            fields["price_cents"] = ITEM_PRICES_CENTS[fields["item"]]
        g = Gift(tree_id=tree_id, author=users[author], note=note,
                 created_at=now - timedelta(hours=hours), **fields)
        db.session.add(g)
        return g

    for tree_id, author, hours, note, extra in GIFTS:
        g = gift(tree_id, author, hours, note, extra)
        if g.tier != "words":
            continue
        for neighbour in adopters(tree_id):
            if neighbour is users[author]:
                continue
            read = hours > READ_AFTER_H
            db.session.add(NoteNotification(user_id=neighbour.id, gift=g, is_read=read))
            if read:
                db.session.add(NoteRead(gift=g, user=neighbour,
                                        read_at=g.created_at + timedelta(hours=3)))

    tree_id, author, taker, hours, note, extra = TAKEN
    taken = gift(tree_id, author, hours, note, extra)
    took = taken.created_at + timedelta(hours=1)
    db.session.add(Claim(gift=taken, user=users[taker], code=_new_code(), created_at=took,
                         expires_at=took + timedelta(minutes=30),
                         redeemed_at=took + timedelta(minutes=12)))

    for tree_id, author, recipient, hours, text in MESSAGES:
        message = Message(tree_id=tree_id, author=users[author], recipient=users[recipient],
                          content=text, created_at=now - timedelta(hours=hours))
        db.session.add(message)
        db.session.flush()
        db.session.add(Notification(user_id=users[recipient].id, actor_id=users[author].id,
                                    tree_id=tree_id, message_id=message.id,
                                    type="new_message", created_at=message.created_at))

    for name, interests in PROFILES.items():
        db.session.add(UserProfile(tree_id=users[name].adopted_tree_id, user_id=users[name].id,
                                   interests="; ".join(interests),
                                   updated_at=now - timedelta(days=2)))
    for tree_id, hours, activity, content in TREE_POSTS:
        db.session.add(TreePost(tree_id=tree_id, activity=activity, content=content,
                                created_at=now - timedelta(hours=hours)))

    for tree_id, name, hours, summary, mood in MEMORIES:
        db.session.add(TreeMemory(tree_id=tree_id, user=users[name], summary=summary,
                                  mood=mood, created_at=now - timedelta(hours=hours)))

    more = _neighbours(now, random.Random("neighbours-2026"))
    db.session.commit()
    return (f"{len(users) + more['users']} users (password '{DEMO_PASSWORD}'), "
            f"{len(GIFTS) + 1 + more['gifts']} gifts, "
            f"{len(MESSAGES) + more['messages']} messages, {len(MEMORIES)} memories, "
            f"{len(TREE_POSTS)} tree suggestions")


# --- More neighbours all over town ------------------------------------------

NEIGHBOUR_NAMES = [
    "Leonie", "Maximilian", "Hannah", "Paul", "Lea", "Elias", "Marie", "Noah", "Sophia",
    "Ben", "Emilia", "Luis", "Clara", "Finn", "Johanna", "Moritz", "Ida", "Simon", "Lina",
    "David", "Nora", "Jakob", "Amelie", "Vincent", "Greta", "Raphael", "Helena", "Samuel",
    "Valentina", "Konstantin", "Frieda", "Oskar", "Yasmin", "Emre", "Zeynep", "Mateo",
    "Chiara", "Luca", "Mila", "Anton", "Marlene", "Leon", "Pia", "Florian", "Magdalena",
    "Quirin", "Vroni", "Korbinian", "Resi", "Xaver",
]
# More trees on the Garching campus (the city ones are picked per district)
CAMPUS_TREES = [1501, 1503, 1506, 1508]

NOTES = [
    "Servus from {hood}! Have a lovely day.",
    "The morning light under this tree is pure magic.",
    "Whoever finds this: you're doing great.",
    "Best picnic spot in {hood}. Bring a blanket.",
    "Saw a squirrel doing parkour up here.",
    "Thank you, neighbours, for keeping our tree so tidy!",
    "Feierabend! Best bench in {hood}.",
    "Leaves are turning gold. Come and have a look before they fall.",
    "Hello from the dog walkers of {hood}!",
    "Sat here with a book for an hour. Highly recommended.",
    "Little reminder: drink some water today.",
    "Our tree got a visit from a woodpecker this morning!",
]
THING_NOTES = [
    "A {item} on me. Enjoy!",
    "For the next person who needs a break.",
    "Pass it on, neighbour!",
    "Treat yourself, you deserve it.",
    "Because Mondays are hard.",
]
CARE_NOTES = {
    "water": "Gave it a good drink, the soil was very dry.",
    "cleanPit": "Picked up the litter around the trunk.",
}
REPORT_NOTES = {
    "fullBin": "The bin next to the tree is overflowing.",
    "damage": "Someone carved into the bark, please have a look.",
    "noise": "Loud construction next to the tree all week.",
}
CHATS = [
    "Coffee under our tree on Saturday?",
    "Thanks for watering it last week!",
    "Did you see the squirrel? It was back today.",
    "Shall we hang a few Brezn for the neighbours?",
    "Welcome to the tree, nice to have you here!",
]
CITY_CENTRE = (48.1374, 11.5755)


def _neighbours(now, rng):
    """Adds NEIGHBOUR_NAMES as adopters of trees across many districts and
    on the Garching campus, with their gifts and messages. Returns counts."""
    from db import haversine_m

    taken = {tree for tree, _ in USERS.values()} | {g[0] for g in GIFTS}
    by_hood = {}
    for t in Tree.query.filter(Tree.latitude.isnot(None)).order_by(Tree.id):
        if t.id in taken or "Garching" in (t.neighborhood or ""):
            continue
        by_hood.setdefault(t.neighborhood or "München", []).append(t)
    # Districts nearest the centre first; in each, its most central tree
    hoods = sorted(by_hood, key=lambda h: min(
        haversine_m(*CITY_CENTRE, t.latitude, t.longitude) for t in by_hood[h]))
    names = iter(NEIGHBOUR_NAMES)
    trees = [db.session.get(Tree, i) for i in CAMPUS_TREES]
    trees += [min(by_hood[h], key=lambda t: haversine_m(*CITY_CENTRE, t.latitude, t.longitude))
              for h in hoods]
    counts = {"users": 0, "gifts": 0, "messages": 0}

    def ago(max_hours):
        return now - timedelta(hours=rng.uniform(0.5, max_hours))

    for tree in trees:
        group = []
        for _ in range(rng.choice((1, 1, 2, 2, 3))):
            name = next(names, None)
            if name is None:
                break
            days = rng.randint(2, 70)
            user = User(username=name, adopted_tree_id=tree.id,
                        created_at=now - timedelta(days=days, hours=3),
                        adopted_at=now - timedelta(days=days))
            user.set_password(DEMO_PASSWORD)
            db.session.add(user)
            group.append(user)
        if not group:
            break
        db.session.flush()
        for user in group:
            db.session.add(UserProfile(tree_id=tree.id, user_id=user.id,
                                       interests="; ".join(rng.sample(INTEREST_POOL, 3)),
                                       updated_at=ago(240)))
        counts["users"] += len(group)
        hood = (tree.neighborhood or "München").replace("Garching Forschungszentrum",
                                                         "the campus")
        shop, distance = nearest(tree.latitude, tree.longitude)
        for _ in range(rng.randint(1, 6)):
            author = rng.choice(group)
            kind = rng.choices(("words", "thing", "care", "report"), (5, 3, 2, 1))[0]
            if kind == "thing" and distance > 280:
                kind = "words"  # no shop near this tree
            when = ago(150)
            if kind == "words":
                g = Gift(tree=tree, author=author, tier="words", created_at=when,
                         note=rng.choice(NOTES).format(hood=hood),
                         pinned=rng.random() < 0.15, anonymous=rng.random() < 0.15)
                for other in group:
                    if other is not author:
                        db.session.add(NoteNotification(user_id=other.id, gift=g,
                                                        is_read=rng.random() < 0.5))
            elif kind == "thing":
                item = rng.choice(shop["items"])
                g = Gift(tree=tree, author=author, tier="thing", created_at=when,
                         item=item, shop_id=shop["id"], price_cents=ITEM_PRICES_CENTS[item],
                         note=rng.choice(THING_NOTES).format(item=item.capitalize()),
                         anonymous=rng.random() < 0.2)
            elif kind == "care":
                care = rng.choice(list(CARE_NOTES))
                g = Gift(tree=tree, author=author, tier="time", created_at=when, care=care,
                         has_photo=True, note=CARE_NOTES[care])
            else:
                report = rng.choice(list(REPORT_NOTES))
                g = Gift(tree=tree, author=author, tier="time", created_at=when,
                         report=report, note=REPORT_NOTES[report])
            db.session.add(g)
            counts["gifts"] += 1
        if len(group) > 1 and rng.random() < 0.7:
            author, recipient = rng.sample(group, 2)
            message = Message(tree=tree, author=author, recipient=recipient,
                              content=rng.choice(CHATS), created_at=ago(72))
            db.session.add(message)
            db.session.flush()
            db.session.add(Notification(user_id=recipient.id, actor_id=author.id,
                                        tree_id=tree.id, message_id=message.id,
                                        type="new_message", created_at=message.created_at))
            counts["messages"] += 1
    return counts
