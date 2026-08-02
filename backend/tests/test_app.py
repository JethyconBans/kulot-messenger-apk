import os
import unittest
from pathlib import Path

TEST_DB = Path(__file__).with_name("test_messenger.db")
if TEST_DB.exists():
    TEST_DB.unlink()

os.environ["DATABASE_URL"] = f"sqlite:///{TEST_DB.as_posix()}"
os.environ["SECRET_KEY"] = "test-secret"
os.environ["SOCKETIO_ASYNC_MODE"] = "threading"

from app import app, db, socketio  # noqa: E402


def auth_header(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


class MessengerApiTest(unittest.TestCase):
    @classmethod
    def tearDownClass(cls):
        with app.app_context():
            db.session.remove()
            db.drop_all()
        if TEST_DB.exists():
            TEST_DB.unlink()

    def test_register_login_chat_presence(self):
        client = app.test_client()

        alice_response = client.post(
            "/api/register", json={"username": "Alice", "password": "secret1"}
        )
        bob_response = client.post(
            "/api/register", json={"username": "Bob", "password": "secret2"}
        )
        self.assertEqual(alice_response.status_code, 201)
        self.assertEqual(bob_response.status_code, 201)

        alice = alice_response.get_json()
        bob = bob_response.get_json()

        alice_socket = socketio.test_client(app, auth={"token": alice["token"]})
        self.assertTrue(alice_socket.is_connected())

        users_response = client.get(
            "/api/users", headers=auth_header(bob["token"])
        )
        users = users_response.get_json()["users"]
        self.assertEqual(users[0]["username"], "Alice")
        self.assertTrue(users[0]["online"])

        message_response = client.post(
            "/api/messages",
            headers=auth_header(bob["token"]),
            json={
                "receiver_id": alice["user"]["id"],
                "body": "Hello Alice",
            },
        )
        self.assertEqual(message_response.status_code, 201)

        history_response = client.get(
            f"/api/messages/{bob['user']['id']}",
            headers=auth_header(alice["token"]),
        )
        history = history_response.get_json()["messages"]
        self.assertEqual(len(history), 1)
        self.assertEqual(history[0]["body"], "Hello Alice")
        self.assertIsNotNone(history[0]["read_at"])

        alice_socket.disconnect()


if __name__ == "__main__":
    unittest.main()
