import 'package:flutter/material.dart';

/// Mock content for the prototype. Replace with backend data later.

class Person {
  const Person(this.name, this.color, {this.role = ''});
  final String name;
  final Color color;
  final String role;

  String get initial => name.isEmpty ? '?' : name[0].toUpperCase();
}

const people = <Person>[
  Person('Anjan', Color(0xFF8A6D4B), role: '42 visits'),
  Person('Marta', Color(0xFFB0735A), role: 'Storyteller'),
  Person('Sepp', Color(0xFF5E7C55), role: 'Tree elder'),
  Person('Jonas', Color(0xFF6B7F99)),
  Person('Yuki', Color(0xFF9A6E8F)),
  Person('Lena', Color(0xFFC08A3E)),
];

class TreeInfo {
  const TreeInfo({
    required this.id,
    required this.name,
    required this.title,
    required this.species,
    required this.latin,
    required this.location,
    required this.distanceM,
    required this.ageYears,
    required this.heightM,
    required this.health,
    required this.co2Kg,
    required this.rootedCount,
    required this.storiesCount,
    required this.nearbyNow,
    required this.story,
    required this.mapPos,
    required this.photo,
  });

  final String id;
  final String name;
  final String title;
  final String species;
  final String latin;
  final String location;
  final int distanceM;
  final int ageYears;
  final int heightM;
  final String health;
  final int co2Kg;
  final int rootedCount;
  final int storiesCount;
  final int nearbyNow;
  final String story;

  /// Position on the mock map, as a fraction of map width/height.
  final Offset mapPos;

  /// Gradient used as photo placeholder.
  final List<Color> photo;

  int get walkMinutes => (distanceM / 80).ceil().clamp(1, 99);
}

const stina = TreeInfo(
  id: 'MUC-0412',
  name: 'Stina',
  title: 'Stina the Beech',
  species: 'Beech',
  latin: 'Fagus sylvatica',
  location: 'Englischer Garten, Munich',
  distanceM: 18,
  ageYears: 120,
  heightM: 18,
  health: 'A-',
  co2Kg: 21,
  rootedCount: 128,
  storiesCount: 214,
  nearbyNow: 8,
  story: 'Planted around 1904 near the Kleinhesseloher lake. She survived two '
      'wars, one lightning strike, and countless beer garden summers. Locals '
      'leave her poems in bark crevices.',
  mapPos: Offset(0.42, 0.40),
  photo: [Color(0xFF9CC46A), Color(0xFF3F6B2E), Color(0xFF1F3B1A)],
);

const nearbyTrees = <TreeInfo>[
  stina,
  TreeInfo(
    id: 'MUC-0388',
    name: 'Ottilie',
    title: 'Ottilie the Oak',
    species: 'Oak',
    latin: 'Quercus robur',
    location: 'Englischer Garten, Munich',
    distanceM: 62,
    ageYears: 210,
    heightM: 24,
    health: 'B+',
    co2Kg: 34,
    rootedCount: 54,
    storiesCount: 39,
    nearbyNow: 3,
    story: 'The oldest oak on the meadow. Kids have climbed her lowest branch '
        'for generations — the bark there is polished smooth.',
    mapPos: Offset(0.20, 0.62),
    photo: [Color(0xFFB9C77A), Color(0xFF59713A), Color(0xFF2B3A1C)],
  ),
  TreeInfo(
    id: 'MUC-0517',
    name: 'Mia',
    title: 'Mia the Maple',
    species: 'Maple',
    latin: 'Acer platanoides',
    location: 'Englischer Garten, Munich',
    distanceM: 140,
    ageYears: 65,
    heightM: 14,
    health: 'A',
    co2Kg: 15,
    rootedCount: 22,
    storiesCount: 4,
    nearbyNow: 1,
    story: 'Turns the whole path orange in October. A favourite spot for '
        'autumn photos and first dates.',
    mapPos: Offset(0.70, 0.22),
    photo: [Color(0xFFE7B45A), Color(0xFFB4602E), Color(0xFF5A2E16)],
  ),
  TreeInfo(
    id: 'MUC-0601',
    name: 'Luis',
    title: 'Luis the Linden',
    species: 'Linden',
    latin: 'Tilia cordata',
    location: 'Englischer Garten, Munich',
    distanceM: 260,
    ageYears: 90,
    heightM: 20,
    health: 'B',
    co2Kg: 19,
    rootedCount: 37,
    storiesCount: 12,
    nearbyNow: 0,
    story: 'Smells of honey in June. Bees love him, and so do the people '
        'napping in his shade.',
    mapPos: Offset(0.58, 0.74),
    photo: [Color(0xFFC9D98A), Color(0xFF6E8E3E), Color(0xFF34481E)],
  ),
];

class Post {
  Post({
    required this.author,
    required this.meta,
    required this.text,
    this.likes = 0,
    this.replies = 0,
    this.photo,
    this.isMeetup = false,
  });

  final Person author;
  final String meta;
  final String text;
  int likes;
  final int replies;
  bool liked = false;
  bool joined = false;

  /// Gradient for a photo placeholder, if the post has a photo.
  final List<Color>? photo;
  final bool isMeetup;
}

const you = Person('You', Color(0xFF1F4A2C));
const anonymousPerson = Person('Anonymous', Color(0xFF8C8C80));

/// Wall posts per tree id. Simple in-memory store for the prototype.
class WallStore extends ChangeNotifier {
  WallStore() {
    _posts[stina.id] = [
      Post(
        author: people[3],
        meta: '12 min ago • Unlocked at tree',
        text: 'Came for a run, stayed for an hour. Whoever left the sourdough '
            'starter tip in the tin — it worked! Danke!',
        likes: 18,
      ),
      Post(
        author: people[4],
        meta: 'Organizer • 6 visits',
        text: 'Sunday sketch meetup under Stina was magic. 6 strangers, 1 tree, '
            'endless tea. Next one 14th?',
        likes: 31,
        photo: const [Color(0xFFE9C9A0), Color(0xFFB98A5A), Color(0xFF6E8E4E)],
        isMeetup: true,
      ),
      Post(
        author: people[5],
        meta: '2h ago • 40m away',
        text: 'Sat under this beech during the storm last week. A stranger '
            'shared their umbrella and we talked for an hour. This tree saw '
            'it all.',
        likes: 24,
        replies: 3,
      ),
      Post(
        author: people[1],
        meta: 'Yesterday • Regular',
        text: "Left a sketch of Stina's roots in the little tin box. Take one, "
            'leave one. She connects us all.',
        likes: 12,
      ),
    ];
  }

  final Map<String, List<Post>> _posts = {};

  List<Post> postsFor(String treeId) => _posts[treeId] ?? const [];

  void add(String treeId, String text, {bool anonymous = false}) {
    _posts.putIfAbsent(treeId, () => []).insert(
          0,
          Post(
            author: anonymous ? anonymousPerson : you,
            meta: 'Just now • At the tree',
            text: text,
          ),
        );
    notifyListeners();
  }

  void toggleLike(Post p) {
    p.liked = !p.liked;
    p.likes += p.liked ? 1 : -1;
    notifyListeners();
  }

  void toggleJoin(Post p) {
    p.joined = !p.joined;
    notifyListeners();
  }
}

