"""Notification events, isolation and cleanup using a temporary database."""
import unittest
from test_support import assert_test_database
from app import app
from auth import issue_token
from db import Gift, Message, NoteNotification, NoteRead, Notification, Tree, User, db


class NotificationTests(unittest.TestCase):
    def setUp(self):
        app.config['TESTING'] = True
        with app.app_context():
            assert_test_database(db)
            for model in (NoteNotification, NoteRead, Gift, Notification, Message, User, Tree):
                db.session.query(model).delete()
            db.session.commit()
            users = [User(username=name, password_hash='unused', is_admin=(name == 'admin'))
                     for name in ('alice', 'bob', 'charlie', 'visitor', 'admin')]
            trees = [
                Tree(tree_code='tree-one', latitude=48.14, longitude=11.57),
                Tree(tree_code='tree-two', latitude=48.16, longitude=11.57),
            ]
            db.session.add_all(users + trees)
            db.session.commit()
            self.ids = {u.username: u.id for u in users}
            self.tokens = {u.username: issue_token(u) for u in users}
            self.trees = [t.id for t in trees]
        self.client = app.test_client()

    def headers(self, name):
        return {'Authorization': 'Bearer ' + self.tokens[name]}

    # Standing at tree 0 or 1 (leaving and reading messages needs you there)
    AT = ({'lat': 48.14, 'lon': 11.57}, {'lat': 48.16, 'lon': 11.57})

    def adopt(self, name, tree=0):
        return self.client.post(f'/trees/{self.trees[tree]}/adopt', headers=self.headers(name))

    def join_quietly(self, name, tree=0):
        """Makes `name` an adopter without an adoption notification."""
        with app.app_context():
            db.session.get(User, self.ids[name]).adopted_tree_id = self.trees[tree]
            db.session.commit()

    def message(self, name, tree=0, to='bob'):
        return self.client.post(f'/trees/{self.trees[tree]}/messages', json={'content': 'Hello', 'recipient_id': self.ids[to], **self.AT[tree]}, headers=self.headers(name))

    def notifications(self, name, query=''):
        return self.client.get('/notifications' + query, headers=self.headers(name))

    def test_message_recipients_and_visitor(self):
        self.adopt('alice'); self.adopt('bob'); self.adopt('charlie', 1)
        response = self.message('alice')
        self.assertEqual(response.status_code, 201)
        self.assertEqual(len([n for n in self.notifications('bob').json if n['type'] == 'new_message']), 1)
        self.assertFalse(any(n['type'] == 'new_message' for n in self.notifications('alice').json))
        self.assertEqual(self.notifications('charlie').json, [])
        self.assertEqual(self.message('visitor').status_code, 403)
        self.assertEqual(self.message('charlie').status_code, 403)
        self.join_quietly('visitor')
        self.assertEqual(self.message('visitor').status_code, 201)
        # Only the recipient (bob) hears about it.
        self.assertTrue(any(n['actor_username'] == 'visitor' and n['tree_code'] == 'tree-one' for n in self.notifications('bob').json))
        self.assertFalse(any(n['actor_username'] == 'visitor' for n in self.notifications('alice').json))
        self.assertEqual(self.notifications('visitor').json, [])

    def test_adoption_repeat_failure_and_rejoin(self):
        self.assertEqual(self.adopt('alice').status_code, 201)
        self.assertEqual(self.notifications('alice').json, [])
        self.assertEqual(self.adopt('bob').status_code, 201)
        self.assertEqual(len(self.notifications('alice').json), 1)
        self.assertEqual(self.notifications('bob').json, [])
        self.assertEqual(self.adopt('bob').status_code, 200)
        self.assertEqual(self.adopt('bob', 1).status_code, 409)
        self.assertEqual(len(self.notifications('alice').json), 1)
        self.assertEqual(self.client.delete(f'/trees/{self.trees[0]}/adopt', headers=self.headers('bob')).status_code, 204)
        self.assertEqual(self.adopt('bob').status_code, 201)
        self.assertEqual(len(self.notifications('alice').json), 2)

    def test_read_endpoints_and_authorization(self):
        self.adopt('alice'); self.adopt('bob'); self.join_quietly('visitor')
        self.message('visitor', to='alice'); self.message('visitor', to='bob')
        rows = self.notifications('alice').json
        self.assertEqual(len(rows), 2)
        self.assertGreater(rows[0]['id'], rows[1]['id'])
        self.assertEqual(len(self.notifications('alice', '?limit=1').json), 1)
        self.assertEqual(self.notifications('alice', '?limit=0').status_code, 400)
        n = rows[0]['id']
        self.assertEqual(self.client.patch(f'/notifications/{n}/read', headers=self.headers('bob')).status_code, 404)
        self.assertTrue(self.client.patch(f'/notifications/{n}/read', headers=self.headers('alice')).json['is_read'])
        self.assertEqual(self.client.patch(f'/notifications/{n}/read', headers=self.headers('alice')).status_code, 200)
        self.assertEqual(len(self.notifications('alice', '?unread=true').json), 1)
        self.assertEqual(self.client.get('/notifications/unread-count', headers=self.headers('alice')).json['unread_count'], 1)
        self.assertEqual(self.client.post('/notifications/read-all', headers=self.headers('alice')).json['updated_count'], 1)
        self.assertEqual(self.client.post('/notifications/read-all', headers=self.headers('alice')).json['updated_count'], 0)
        self.assertEqual(self.client.get('/notifications/unread-count', headers=self.headers('bob')).json['unread_count'], 1)
        for method, path in [('get', '/notifications'), ('get', '/notifications/unread-count'), ('patch', f'/notifications/{n}/read'), ('post', '/notifications/read-all')]:
            self.assertEqual(getattr(self.client, method)(path).status_code, 401)

    def test_unread_messages_per_tree(self):
        # alice adopted tree one (bob joins later, which notifies her too)
        self.adopt('alice'); self.adopt('bob')
        self.assertEqual(self.message('bob', to='alice').status_code, 201)
        self.assertEqual(self.message('bob', to='alice').status_code, 201)
        self.join_quietly('charlie', 1)
        count = lambda query: self.client.get('/notifications/unread-count' + query,
                                              headers=self.headers('alice')).json['unread_count']
        tree = f'?tree_id={self.trees[0]}&type=new_message'
        self.assertEqual(count(tree), 2)
        self.assertEqual(count(f'?tree_id={self.trees[0]}'), 3)  # + bob adopting
        self.assertEqual(count(f'?tree_id={self.trees[1]}&type=new_message'), 0)
        read = self.client.post('/notifications/read-all' + tree, headers=self.headers('alice'))
        self.assertEqual(read.json['updated_count'], 2)
        self.assertEqual(count(tree), 0)
        self.assertEqual(count(''), 1)  # the adoption notification is still unread
        for query in ('?tree_id=abc', '?type=gift'):
            self.assertEqual(self.client.get('/notifications/unread-count' + query,
                                             headers=self.headers('alice')).status_code, 400)

    def test_nearby_delivery_is_once_and_only_at_the_adopted_tree(self):
        self.adopt('alice')
        self.adopt('bob')
        message = self.message('bob', to='alice')
        self.assertEqual(message.status_code, 201)
        with app.app_context():
            db.session.add(Notification(
                user_id=self.ids['alice'], actor_id=self.ids['charlie'],
                tree_id=self.trees[1], type='new_adopter',
            ))
            db.session.commit()

        def nearby(name, tree=0, lat=48.14):
            return self.client.post('/notifications/nearby', headers=self.headers(name),
                                    json={'tree_id': self.trees[tree], 'lat': lat, 'lon': 11.57})

        self.assertEqual(nearby('alice', lat=48.16).json, [])
        self.assertEqual(nearby('alice', tree=1, lat=48.16).json, [])
        self.assertEqual(nearby('visitor').json, [])
        self.assertEqual(nearby('bob').json, [])
        self.assertEqual(len(self.notifications('alice', '?unread=true').json), 3)

        pending = nearby('alice', lat=48.14030).json  # About 33 m away.
        self.assertEqual([row['type'] for row in pending], ['new_adopter', 'new_message'])
        self.assertTrue(all(not row['is_read'] for row in pending))
        self.assertEqual(nearby('alice').json, pending)
        ids = [row['id'] for row in pending]
        ids.append(next(row['id'] for row in self.notifications('alice').json
                        if row['tree_id'] == self.trees[1]))
        for name in ('bob', 'alice', 'alice'):
            self.assertEqual(self.client.post('/notifications/nearby/seen',
                                              json={'ids': ids}, headers=self.headers(name)).status_code, 204)
            if name == 'bob':
                self.assertEqual(nearby('alice').json, pending)
        self.assertEqual(nearby('alice').json, [])
        self.assertEqual([row['tree_id'] for row in self.notifications('alice', '?unread=true').json],
                         [self.trees[1]])
        with app.app_context():
            self.assertIsNotNone(db.session.get(Message, message.json['id']))

    def test_nearby_requires_authentication_and_valid_coordinates(self):
        self.assertEqual(self.client.post('/notifications/nearby').status_code, 401)
        self.assertEqual(self.client.post('/notifications/nearby/seen').status_code, 401)
        for ids in ([], [True], [-1], [2**63], list(range(1, 22))):
            self.assertEqual(self.client.post('/notifications/nearby/seen', json={'ids': ids},
                                              headers=self.headers('alice')).status_code, 400)
        for payload in ({}, {'lat': True, 'lon': 11.57}, {'lat': 91, 'lon': 11.57},
                        {'lat': 48.14, 'lon': 181}, {'lat': 48.14, 'lon': 11.57, 'tree_id': 0}):
            self.assertEqual(self.client.post('/notifications/nearby', json=payload,
                                              headers=self.headers('alice')).status_code, 400)

    def test_community_alerts_and_personal_message_count_are_independent(self):
        self.adopt('alice')
        self.join_quietly('bob')
        self.join_quietly('charlie')
        tree_id = self.trees[0]
        self.join_quietly('admin', 1)
        message = self.message('bob', to='alice')
        self.assertEqual(message.status_code, 201)
        gift = self.client.post(f'/trees/{tree_id}/gifts',
                                json={'tier': 'words', 'note': 'Hello everyone', 'anonymous': True, **self.AT[0]},
                                headers=self.headers('bob'))
        self.assertEqual(gift.status_code, 201)

        def nearby(name, lat=48.14, tree=tree_id):
            return self.client.post('/notifications/nearby', headers=self.headers(name),
                                    json={'tree_id': tree, 'lat': lat, 'lon': 11.57}).json

        self.assertEqual(nearby('alice', 48.15), [])
        self.assertEqual(nearby('bob'), [])
        self.assertEqual(nearby('visitor'), [])
        self.assertEqual(nearby('admin', 48.16, self.trees[1]), [])
        alerts = {row['type']: row for row in nearby('alice')}
        self.assertEqual(set(alerts), {'new_note', 'new_message'})
        note = alerts['new_note']
        self.assertEqual(note['gift_id'], gift.json['id'])
        self.assertNotIn('actor_username', note)
        self.assertNotIn('Hello everyone', note['body'])
        count_url = f'/notifications/unread-count?tree_id={tree_id}&type=new_message'
        self.assertEqual(self.client.get(count_url, headers=self.headers('alice')).json,
                         {'unread_count': 1, 'unread_personal_count': 1})

        ack = self.client.post('/notifications/nearby/seen',
                               json={'ids': [alerts['new_message']['id']], 'note_ids': [note['id']]},
                               headers=self.headers('alice'))
        self.assertEqual(ack.status_code, 204)
        self.assertEqual(nearby('alice'), [])
        self.assertEqual(self.client.get(count_url, headers=self.headers('alice')).json,
                         {'unread_count': 0, 'unread_personal_count': 1})
        self.assertEqual(self.client.get(count_url, headers=self.headers('bob')).json[
            'unread_personal_count'], 0)
        self.assertEqual([row['type'] for row in nearby('charlie')], ['new_note'])

        note_url = f"/gifts/{gift.json['id']}/read"
        for name in ('alice', 'charlie'):
            self.assertEqual(self.client.post(note_url, json=self.AT[0], headers=self.headers(name)).status_code, 200)
            self.assertEqual(nearby(name), [])
        self.assertEqual(self.client.post(f"/messages/{message.json['id']}/read",
                                         json=self.AT[0], headers=self.headers('alice')).status_code, 204)
        self.assertEqual(self.client.get(count_url, headers=self.headers('alice')).json[
            'unread_personal_count'], 0)

    def test_cleanup_message_user_and_tree(self):
        self.adopt('alice'); self.adopt('bob'); self.join_quietly('visitor')
        message = self.message('visitor').json
        self.assertEqual(self.client.delete(f"/messages/{message['id']}", headers=self.headers('visitor')).status_code, 204)
        with app.app_context():
            self.assertEqual(Notification.query.filter_by(type='new_message').count(), 0)
            db.session.delete(db.session.get(User, self.ids['bob']))
            db.session.commit()
            self.assertEqual(Notification.query.count(), 0)
        self.message('visitor', to='alice')
        with app.app_context():
            db.session.delete(db.session.get(Tree, self.trees[0]))
            db.session.commit()
            self.assertEqual(Notification.query.count(), 0)

    def test_community_alert_cleanup_does_not_remove_other_recipients(self):
        for name in ('alice', 'bob', 'charlie'):
            self.join_quietly(name)
        tree_id = self.trees[0]
        gift = self.client.post(f'/trees/{tree_id}/gifts',
                                json={'tier': 'words', 'note': 'Hello under the tree', **self.AT[0]},
                                headers=self.headers('alice'))
        self.assertEqual(gift.status_code, 201)
        with app.app_context():
            db.session.delete(db.session.get(User, self.ids['bob']))
            db.session.commit()
            remaining = NoteNotification.query.filter_by(gift_id=gift.json['id']).one()
            self.assertEqual(remaining.user_id, self.ids['charlie'])

            db.session.delete(db.session.get(Gift, gift.json['id']))
            db.session.commit()
            self.assertEqual(NoteNotification.query.count(), 0)

    def test_admin_and_constraints(self):
        self.adopt('alice'); self.adopt('bob')
        with self.client.session_transaction() as session:
            session['admin_uid'] = self.ids['admin']
        self.assertIn('tree-one', self.client.get('/admin/notifications').get_data(as_text=True))
        self.assertIn('Unread notifications', self.client.get('/admin/').get_data(as_text=True))
        with app.app_context():
            from sqlalchemy.exc import IntegrityError
            db.session.add(Notification(user_id=self.ids['alice'], actor_id=self.ids['bob'], tree_id=self.trees[0], type='invalid'))
            with self.assertRaises(IntegrityError):
                db.session.commit()
            db.session.rollback()
