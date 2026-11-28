import requests

BASE_URL = "http://127.0.0.1:5001"
PASSWORD = "password123"

TEST_USERS = [
    ("alice", 1),
    ("bob", 1),
    ("emma", 1),
    ("lena", 2),
    ("max", 2),
    ("sophie", 3),
    ("charlie", None),
]


def create_or_login(username):
    credentials = {
        "username": username,
        "password": PASSWORD,
    }

    response = requests.post(
        f"{BASE_URL}/auth/register",
        json=credentials,
    )

    if response.status_code == 201:
        print(f"[CREATED] {username}")

    elif response.status_code == 409:
        response = requests.post(
            f"{BASE_URL}/auth/login",
            json=credentials,
        )

        if response.status_code == 200:
            print(f"[EXISTS]  {username}")

    response.raise_for_status()
    return response.json()["token"]


def adopt_tree(token, tree_id):
    headers = {
        "Authorization": f"Bearer {token}"
    }

    # Retrieve the actual tree coordinates.
    response = requests.get(
        f"{BASE_URL}/trees/{tree_id}",
        headers=headers,
    )
    response.raise_for_status()
    tree = response.json()

    # Simulated GPS for local testing.
    response = requests.post(
        f"{BASE_URL}/trees/{tree_id}/adopt",
        headers=headers,
        json={
            "latitude": tree["latitude"],
            "longitude": tree["longitude"],
        },
    )

    response.raise_for_status()
    return response.json()


for username, tree_id in TEST_USERS:
    try:
        token = create_or_login(username)

        if tree_id is not None:
            adopt_tree(token, tree_id)
            print(f"          Connected to tree {tree_id}")
        else:
            print("          No adopted tree")

    except requests.RequestException as error:
        print(f"[ERROR] {username}: {error}")

    print()

print("Finished creating test users.")