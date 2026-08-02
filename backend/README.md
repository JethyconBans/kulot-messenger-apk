# Backend

Local development uses SQLite automatically. Cloud deployment uses PostgreSQL when `DATABASE_URL` is present.

Production command:

```text
gunicorn --worker-class eventlet -w 1 --bind 0.0.0.0:$PORT app:app
```

A single Gunicorn worker is intentional for the in-memory presence map. To scale to multiple server instances, add Redis as the Flask-SocketIO message queue and move presence coordination into Redis.
