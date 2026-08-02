from __future__ import annotations

import hashlib
import os
import secrets
import threading
from collections import defaultdict
from datetime import datetime, timezone
from functools import wraps
from pathlib import Path
from typing import Any, Callable

from flask import Flask, jsonify, request
from flask_cors import CORS
from flask_socketio import SocketIO, emit, join_room
from flask_sqlalchemy import SQLAlchemy
from sqlalchemy import Index, or_
from sqlalchemy.exc import IntegrityError
from werkzeug.security import check_password_hash, generate_password_hash

BASE_DIR = Path(__file__).resolve().parent
LOCAL_DB_PATH = BASE_DIR / "messenger.db"


def utc_now() -> datetime:
    return datetime.now(timezone.utc)


def iso_utc(value: datetime | None) -> str | None:
    if value is None:
        return None
    if value.tzinfo is None:
        value = value.replace(tzinfo=timezone.utc)
    return value.astimezone(timezone.utc).isoformat(timespec="seconds")


def normalize_database_url(value: str | None) -> str:
    if not value:
        return f"sqlite:///{LOCAL_DB_PATH.as_posix()}"
    # Some hosts still expose the legacy postgres:// prefix.
    if value.startswith("postgres://"):
        return "postgresql+psycopg://" + value[len("postgres://") :]
    if value.startswith("postgresql://"):
        return "postgresql+psycopg://" + value[len("postgresql://") :]
    return value


def parse_origins(value: str | None) -> str | list[str]:
    if not value or value.strip() == "*":
        return "*"
    return [item.strip() for item in value.split(",") if item.strip()]


app = Flask(__name__)
app.config.update(
    SECRET_KEY=os.getenv("SECRET_KEY", secrets.token_hex(32)),
    SQLALCHEMY_DATABASE_URI=normalize_database_url(os.getenv("DATABASE_URL")),
    SQLALCHEMY_TRACK_MODIFICATIONS=False,
    SQLALCHEMY_ENGINE_OPTIONS={"pool_pre_ping": True},
)

allowed_origins = parse_origins(os.getenv("CORS_ORIGINS"))
CORS(app, resources={r"/api/*": {"origins": allowed_origins}})
db = SQLAlchemy(app)
socketio = SocketIO(
    app,
    cors_allowed_origins=allowed_origins,
    async_mode=os.getenv("SOCKETIO_ASYNC_MODE") or None,
    ping_interval=25,
    ping_timeout=30,
)

presence_lock = threading.Lock()
connected_sids: dict[int, set[str]] = defaultdict(set)
sid_to_user: dict[str, int] = {}


class User(db.Model):
    __tablename__ = "users"

    id = db.Column(db.Integer, primary_key=True)
    username = db.Column(db.String(24), nullable=False)
    username_key = db.Column(db.String(24), nullable=False, unique=True, index=True)
    password_hash = db.Column(db.String(255), nullable=False)
    created_at = db.Column(db.DateTime(timezone=True), nullable=False, default=utc_now)
    last_seen = db.Column(db.DateTime(timezone=True), nullable=True)


class LoginSession(db.Model):
    __tablename__ = "login_sessions"

    id = db.Column(db.Integer, primary_key=True)
    user_id = db.Column(db.Integer, db.ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True)
    token_hash = db.Column(db.String(64), nullable=False, unique=True, index=True)
    created_at = db.Column(db.DateTime(timezone=True), nullable=False, default=utc_now)
    last_used_at = db.Column(db.DateTime(timezone=True), nullable=False, default=utc_now)
    revoked_at = db.Column(db.DateTime(timezone=True), nullable=True)

    user = db.relationship("User", lazy="joined")


class Message(db.Model):
    __tablename__ = "messages"

    id = db.Column(db.Integer, primary_key=True)
    sender_id = db.Column(db.Integer, db.ForeignKey("users.id", ondelete="CASCADE"), nullable=False)
    receiver_id = db.Column(db.Integer, db.ForeignKey("users.id", ondelete="CASCADE"), nullable=False)
    body = db.Column(db.Text, nullable=False)
    created_at = db.Column(db.DateTime(timezone=True), nullable=False, default=utc_now)
    read_at = db.Column(db.DateTime(timezone=True), nullable=True)

    __table_args__ = (
        Index("idx_messages_sender_receiver_id", "sender_id", "receiver_id", "id"),
        Index("idx_messages_receiver_read", "receiver_id", "read_at"),
    )


def init_db() -> None:
    with app.app_context():
        db.create_all()


def token_digest(token: str) -> str:
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


def issue_session(user: User) -> str:
    raw_token = secrets.token_urlsafe(40)
    db.session.add(LoginSession(user_id=user.id, token_hash=token_digest(raw_token)))
    db.session.commit()
    return raw_token


def bearer_token() -> str | None:
    header = request.headers.get("Authorization", "")
    if header.startswith("Bearer "):
        return header[7:].strip()
    return None


def session_by_token(token: str | None, touch: bool = False) -> LoginSession | None:
    if not token:
        return None
    login_session = LoginSession.query.filter_by(
        token_hash=token_digest(token), revoked_at=None
    ).first()
    if login_session is not None and touch:
        login_session.last_used_at = utc_now()
        db.session.commit()
    return login_session


def require_auth(fn: Callable[..., Any]) -> Callable[..., Any]:
    @wraps(fn)
    def wrapper(*args: Any, **kwargs: Any):
        login_session = session_by_token(bearer_token(), touch=True)
        if login_session is None:
            return jsonify({"error": "Unauthorized"}), 401
        return fn(login_session.user, login_session, *args, **kwargs)

    return wrapper


def is_online(user_id: int) -> bool:
    with presence_lock:
        return bool(connected_sids.get(user_id))


def public_user(user: User) -> dict[str, Any]:
    return {
        "id": user.id,
        "username": user.username,
        "online": is_online(user.id),
        "last_seen": iso_utc(user.last_seen),
    }


def public_message(message: Message) -> dict[str, Any]:
    return {
        "id": message.id,
        "sender_id": message.sender_id,
        "receiver_id": message.receiver_id,
        "body": message.body,
        "created_at": iso_utc(message.created_at),
        "read_at": iso_utc(message.read_at),
    }


def validate_message_payload(data: dict[str, Any] | None) -> tuple[int | None, str | None, str | None]:
    payload = data or {}
    try:
        receiver_id = int(payload.get("receiver_id"))
    except (TypeError, ValueError):
        return None, None, "Invalid receiver."

    body = str(payload.get("body", "")).strip()
    if not body:
        return None, None, "Message cannot be empty."
    if len(body) > 2000:
        return None, None, "Message is too long."
    return receiver_id, body, None


def create_message(sender_id: int, receiver_id: int, body: str) -> tuple[Message | None, str | None]:
    receiver = db.session.get(User, receiver_id)
    if receiver is None:
        return None, "User not found."
    message = Message(sender_id=sender_id, receiver_id=receiver_id, body=body)
    db.session.add(message)
    db.session.commit()
    return message, None


def broadcast_message(message: Message) -> None:
    payload = public_message(message)
    socketio.emit("message:new", payload, to=f"user:{message.sender_id}")
    if message.receiver_id != message.sender_id:
        socketio.emit("message:new", payload, to=f"user:{message.receiver_id}")


@app.get("/")
def health():
    return jsonify(
        {
            "name": "Kulot Messenger API",
            "status": "online",
            "time": iso_utc(utc_now()),
        }
    )


@app.get("/api/health")
def api_health():
    try:
        db.session.execute(db.select(User.id).limit(1))
        return jsonify({"status": "online", "database": "connected"})
    except Exception:
        app.logger.exception("Database health check failed")
        return jsonify({"status": "degraded", "database": "unavailable"}), 503


@app.post("/api/register")
def register():
    data = request.get_json(silent=True) or {}
    username = str(data.get("username", "")).strip()
    password = str(data.get("password", ""))
    username_key = username.casefold()

    if len(username) < 3 or len(username) > 24:
        return jsonify({"error": "Username must be 3 to 24 characters."}), 400
    if not username.replace("_", "").isalnum():
        return jsonify({"error": "Use letters, numbers, and underscore only."}), 400
    if len(password) < 6:
        return jsonify({"error": "Password must contain at least 6 characters."}), 400

    now = utc_now()
    user = User(
        username=username,
        username_key=username_key,
        password_hash=generate_password_hash(password),
        created_at=now,
        last_seen=now,
    )
    db.session.add(user)
    try:
        db.session.commit()
    except IntegrityError:
        db.session.rollback()
        return jsonify({"error": "That username is already taken."}), 409

    token = issue_session(user)
    return jsonify({"token": token, "user": public_user(user)}), 201


@app.post("/api/login")
def login():
    data = request.get_json(silent=True) or {}
    username = str(data.get("username", "")).strip()
    password = str(data.get("password", ""))

    user = User.query.filter_by(username_key=username.casefold()).first()
    if user is None or not check_password_hash(user.password_hash, password):
        return jsonify({"error": "Invalid username or password."}), 401

    token = issue_session(user)
    return jsonify({"token": token, "user": public_user(user)})


@app.post("/api/logout")
@require_auth
def logout(current_user: User, login_session: LoginSession):
    del current_user
    login_session.revoked_at = utc_now()
    db.session.commit()
    return jsonify({"ok": True})


@app.get("/api/me")
@require_auth
def me(current_user: User, login_session: LoginSession):
    del login_session
    return jsonify({"user": public_user(current_user)})


@app.get("/api/users")
@require_auth
def list_users(current_user: User, login_session: LoginSession):
    del login_session
    search = str(request.args.get("search", "")).strip().casefold()
    query = User.query.filter(User.id != current_user.id)
    if search:
        query = query.filter(User.username_key.contains(search))
    users = query.order_by(User.username_key.asc()).limit(500).all()
    users.sort(key=lambda item: (not is_online(item.id), item.username_key))
    return jsonify({"users": [public_user(user) for user in users]})


@app.get("/api/messages/<int:other_user_id>")
@require_auth
def message_history(current_user: User, login_session: LoginSession, other_user_id: int):
    del login_session
    other = db.session.get(User, other_user_id)
    if other is None:
        return jsonify({"error": "User not found."}), 404

    messages = (
        Message.query.filter(
            or_(
                (Message.sender_id == current_user.id) & (Message.receiver_id == other_user_id),
                (Message.sender_id == other_user_id) & (Message.receiver_id == current_user.id),
            )
        )
        .order_by(Message.id.desc())
        .limit(200)
        .all()
    )

    now = utc_now()
    unread = Message.query.filter_by(
        sender_id=other_user_id,
        receiver_id=current_user.id,
        read_at=None,
    ).all()
    for message in unread:
        message.read_at = now
    if unread:
        db.session.commit()
        socketio.emit(
            "message:read",
            {"reader_id": current_user.id, "other_user_id": other_user_id, "read_at": iso_utc(now)},
            to=f"user:{other_user_id}",
        )

    return jsonify({"messages": [public_message(message) for message in reversed(messages)]})


@app.post("/api/messages")
@require_auth
def send_message_http(current_user: User, login_session: LoginSession):
    del login_session
    receiver_id, body, error = validate_message_payload(request.get_json(silent=True))
    if error:
        return jsonify({"error": error}), 400
    assert receiver_id is not None and body is not None
    message, error = create_message(current_user.id, receiver_id, body)
    if error:
        return jsonify({"error": error}), 404
    assert message is not None
    broadcast_message(message)
    return jsonify({"message": public_message(message)}), 201


@socketio.on("connect")
def socket_connect(auth: dict[str, Any] | None):
    token = (auth or {}).get("token")
    login_session = session_by_token(str(token) if token else None, touch=True)
    if login_session is None:
        return False

    user_id = int(login_session.user_id)
    with presence_lock:
        connected_sids[user_id].add(request.sid)
        sid_to_user[request.sid] = user_id

    join_room(f"user:{user_id}")
    socketio.emit("presence:update", {"user_id": user_id, "online": True, "last_seen": None})
    emit("session:ready", {"user_id": user_id})
    return True


@socketio.on("disconnect")
def socket_disconnect():
    user_id: int | None = None
    went_offline = False

    with presence_lock:
        user_id = sid_to_user.pop(request.sid, None)
        if user_id is not None:
            connected_sids[user_id].discard(request.sid)
            if not connected_sids[user_id]:
                connected_sids.pop(user_id, None)
                went_offline = True

    if user_id is not None and went_offline:
        last_seen = utc_now()
        user = db.session.get(User, user_id)
        if user is not None:
            user.last_seen = last_seen
            db.session.commit()
        socketio.emit(
            "presence:update",
            {"user_id": user_id, "online": False, "last_seen": iso_utc(last_seen)},
        )


@socketio.on("message:send")
def socket_send_message(data: dict[str, Any] | None):
    with presence_lock:
        sender_id = sid_to_user.get(request.sid)
    if sender_id is None:
        return {"ok": False, "error": "Unauthorized"}

    receiver_id, body, error = validate_message_payload(data)
    if error:
        return {"ok": False, "error": error}
    assert receiver_id is not None and body is not None

    message, error = create_message(sender_id, receiver_id, body)
    if error:
        return {"ok": False, "error": error}
    assert message is not None
    broadcast_message(message)
    return {"ok": True, "message": public_message(message)}


init_db()

if __name__ == "__main__":
    port = int(os.getenv("PORT", "5000"))
    debug = os.getenv("FLASK_DEBUG", "0") == "1"
    print(f"Kulot Messenger server running on http://0.0.0.0:{port}")
    socketio.run(
        app,
        host="0.0.0.0",
        port=port,
        debug=debug,
        allow_unsafe_werkzeug=debug,
        use_reloader=False,
    )
