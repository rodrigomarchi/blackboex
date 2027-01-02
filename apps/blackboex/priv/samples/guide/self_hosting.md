Blackboex runs on your server, with its data in your database. This page is for who installs it and keeps it running.

## Settings

It works without any setting. To change one, write it in the file `.env`, next to `compose.yml`, and run `docker compose up -d`.

### Address

| Setting | What it does |
|---|---|
| `APP_URL` | The public address, used in links, forms and chats |
| `PORT` | The port on the server, by default 4010 |
| `CHECK_ORIGIN` | Other addresses that can open the screens |

Flows and playgrounds call the internet and this server, and nothing else of your private network. To let them reach more, write the hosts in `PRIVATE_HOSTS`, such as `erp.local,192.168.1.20:8080`. Without a port, any port is fine.

To use your own domain, set `APP_URL=https://your-domain`, and put a proxy with TLS in front of the port. The proxy must support WebSockets and send `x-forwarded-proto`.

### Email

Without email, you share invitations as links.

| Setting | What it does |
|---|---|
| `SMTP_HOST` | The email server |
| `SMTP_PORT` | Its port: 465 for TLS from the start, any other for STARTTLS |
| `SMTP_USERNAME`, `SMTP_PASSWORD` | Its account |
| `MAIL_FROM` | Who the messages come from |
| `SMTP_TLS` | `false` only for a server on a private network without TLS |

### Files

The [files]({{page:files}}) are in the database, with everything else.

| Setting | What it does |
|---|---|
| `MAX_FILE_MB` | The size of one file, by default 25 |
| `MAX_PROJECT_FILES_MB` | The space for all the files of a project, by default 5000 |

### Secrets and the rest

| Setting | What it does |
|---|---|
| `SECRET_KEY_BASE` | Protects the sessions. Created by itself on the first start |
| `CLOAK_KEY` | Protects keys and env vars. Created by itself on the first start |
| `POOL_SIZE` | How many connections to the database |
| `OTEL_EXPORTER_OTLP_ENDPOINT` | An OpenTelemetry collector, to receive traces |

## Update

```bash
git pull
docker compose up -d --build
```

The database updates when the server starts, and so do this guide and the examples. Flows that were running continue after it.

## Back up

Save the two: the database, which has the files too, and the secrets. Without `CLOAK_KEY`, nobody can read the keys and the env vars in the backup.

```bash
docker compose exec db pg_dump -U blackboex blackboex > blackboex.sql
docker compose exec app cat /data/secrets.env > secrets.env
```

> [!WARNING]
> The file with the secrets opens everything that is encrypted. Keep it in another place, away from the backup of the database.
