# Music Room

Music Room is a collaborative music app, built for the 42 school "Music Room" project. People join a room, propose
tracks and vote for the one that plays next. The owner of a device can let friends control what it plays.

The subject asks for two of its three services:

- **Music Track Vote**: implemented. Rooms are public or private, and their queue is ordered by votes. Voting is open
  to everyone, to invited users only, or to people at a given place during a given time window. In the app, the owner
  invites people (friends or not), edits the room's name, visibility and voting rule, or deletes it; an invited user
  can leave.
- **Music Control Delegation**: implemented in the API (`/v1/devices`, `/v1/delegations`) and in the app. The owner of
  a device lets a friend play, pause, seek or skip on it, until the delegation is removed or until a chosen date
  (room screen > "Share control"). The owner also picks which of their devices makes the sound ("Play on another
  device") and renames them in Profile > My devices.
- **Music Playlist Editor**: not implemented.

The tracks come from Jamendo. Sign in with an email and password or with Google.

## Architecture

```text
Flutter app (Android, web)
   |  REST + JSON: every read and write
   |  Socket.IO: notifications from the server
   v
Fastify API (Node 22) --- MariaDB   users, rooms, queue, votes, friends, devices, delegations
                      --- Redis     rate limits, Socket.IO adapter, playback state
                      --- Jamendo   track search and stream URLs
                      --- SMTP      Mailpit, or a real server
```

Everything runs in Docker Compose (`infra/`) and is driven by the root `Makefile`.

### Why these choices

- **REST + JSON (`/v1`)**: every read and write is a plain HTTP route, the same for the app and the Swagger
  page. Each route has a zod schema that validates the request, serializes the answer and generates the OpenAPI
  document. Errors are `application/problem+json` (RFC 9457) with a stable `code` the app branches on.
- **Socket.IO next to REST**: a write always goes through REST, and the socket only tells clients that something
  changed. `room.changed`, `rooms.changed`, `friends.changed` and `delegations.changed` carry ids, not data: the app
  fetches the new state through REST. REST stays the only source of truth, and a missed event is repaired by the next
  fetch (the app reloads its screens after a reconnection). One exception: `room.playback` carries the playback state
  itself, the same body as `GET /v1/rooms/{id}/playback`.
- **Fastify on Node 22**: schema-first routes (`fastify-type-provider-zod`) give validation, serialization and the
  Swagger page from one definition. Its built-in logger (pino) lets us redact secrets and tag each line with the
  client (`backend/src/logger.js`).
- **MariaDB**: the data is relational (users, friendships, rooms, members, queue, votes, devices, delegations). Foreign
  keys and constraints keep it consistent: a vote is keyed by (queued track, user), so nobody votes twice. Writes that
  touch several tables run in transactions. SQL migrations live in `backend/src/db/migrations` and run on `make up`.
- **Redis**: short-lived shared state. It holds the rate-limit counters (`backend/src/security/`), backs the Socket.IO
  Redis adapter (so several API instances could share the same rooms), and keeps the playback state of each room with
  a 24 h expiry (`backend/src/rooms/playback.js`). It runs without persistence: losing it costs a pause, not data.
- **Flutter**: one Dart codebase for the Android app and for the web version. On Android, tokens are kept in
  `flutter_secure_storage` (Keystore).
- **Jamendo**: free catalogue with a public API that returns playable stream URLs. The client ID stays on the server:
  the app goes through `GET /v1/tracks` and `GET /v1/tracks/{id}/stream`.

## Quick start

### Prerequisites

- Docker with Docker Compose
- `make` and `openssl` (used to generate `.env`)
- Flutter 3.47.6, with Chrome for the web version and an Android emulator or USB phone for Android

### First run

```sh
make .env      # creates .env from .env.example with generated passwords and secrets
               # then fill in JAMENDO_CLIENT_ID, and the Google client IDs if needed (see Configuration)
make up        # builds and starts db, redis, mailpit and the api, then runs the migrations
make seed      # demo data: 4 users and 2 rooms
make mobile    # runs the app: on the Android device if one is connected, else in Chrome
```

### Commands

| Command       | Effect                                                                                       |
| ------------- | -------------------------------------------------------------------------------------------- |
| `make up`     | Builds and starts the stack, then runs the migrations. Run it again after a `git pull`.      |
| `make down`   | Stops the stack, the data is kept.                                                           |
| `make seed`   | Adds the demo data.                                                                          |
| `make mobile` | Runs the app. `make mobile d=chrome` picks the device.                                       |
| `make fclean` | Deletes the containers, the database, the images and the app build, after a confirmation.    |
| `make re`     | `make fclean`, then `make up`.                                                               |

- API: <http://localhost:3000>
- Swagger UI: <http://localhost:3000/docs>
- Mailpit: <http://localhost:8025>
- Flutter web (`make mobile` in Chrome): <http://localhost:5000>

On Android, `make mobile` runs `adb reverse tcp:3000 tcp:3000`, so the emulator or phone reaches the API on its own
`localhost:3000`.

### Demo accounts

`make seed` needs `JAMENDO_CLIENT_ID` (it fetches real tracks) and does nothing if the accounts already exist. Its
accounts are already verified, so they log in without any email. Their password is the `SEED_PASSWORD` line of your
`.env`, generated by `make .env`.

| Email                  | Notes                                                                                                    |
| ---------------------- | -------------------------------------------------------------------------------------------------------- |
| `alice@musicroom.test` | Premium plan, owner of the public room "Electro night" (open to everyone), invited to "Friday afterwork" |
| `bob@musicroom.test`   | Owner of the private room "Friday afterwork" (invited users only)                                        |
| `chloe@musicroom.test` |                                                                                                          |
| `david@musicroom.test` | Invited to "Friday afterwork"                                                                            |

## Load

Result on a school PC (Intel Core i7-14700, 15 GiB RAM, API, databases and k6 on the same machine): **1600 users voting
at the same time with p95 < 500 ms**, no error, no vote lost or doubled. Method, steps and bottleneck:
[docs/load/load-report.md](docs/load/load-report.md).

## Configuration

`make .env` creates `.env` from `.env.example`. `.env` is ignored by git and must never be committed.

| Variable                          | Role                                                                                                                                                                        |
| --------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `DB_PASSWORD`, `DB_ROOT_PASSWORD` | Generated by `make .env`.                                                                                                                                                   |
| `JWT_SECRET`                      | Generated by `make .env`. 32 characters minimum, otherwise the API refuses to start.                                                                                        |
| `SEED_PASSWORD`                   | Generated by `make .env`: password of the `make seed` accounts.                                                                                                             |
| `JAMENDO_CLIENT_ID`               | Free client ID from [devportal.jamendo.com](https://devportal.jamendo.com). Without it the API starts, but the music routes answer `503` and `make seed` fails.             |
| `GOOGLE_CLIENT_ID_WEB`            | Google OAuth "Web application" client: Google sign-in on the web, and `serverClientId` of the Android app. `make mobile` passes it to the app at build time.                |
| `GOOGLE_CLIENT_ID_ANDROID`        | Google OAuth "Android" client, bound to the package name `com.example.music_room` and the SHA-1 of the signing key.                                                         |
| `APP_BASE_URL`                    | Address used in email links. Empty: `http://<this computer>:3000`, derived from the hostname by the `Makefile`.                                                             |
| `CORS_ORIGINS`                    | Browser origins allowed to call the API. Empty: `http://localhost:5000`.                                                                                                    |
| `LOG_LEVEL`                       | `info` by default.                                                                                                                                                          |
| `SMTP_*`, `MAIL_FROM`             | Commented out: Mailpit catches the emails. Set them to send through a real mail server (TLS required).                                                                      |

Google client IDs are public identifiers; never put the client secret (`GOCSPX-...`) in `.env`. Without them, Google
sign-in answers `503 oauth_unavailable` and the rest of the app works.

### Backend address in the app

By default the Android app calls `http://localhost:3000` (forwarded by `adb reverse`), and the web app calls port 3000 of
the computer that served it. The address can be changed in the app, for example to reach a laptop on the same Wi-Fi:

- before login: the settings icon ("Server address") on the welcome screen;
- after login: Profile > Settings > Server address.

The address is saved on the device; "Default" goes back to the built-in value
(`mobile/lib/core/server_settings.dart`, `mobile/lib/auth/server_settings_dialog.dart`).

## API reference

- **REST**: Swagger UI at <http://localhost:3000/docs> is the reference for every route, schema
  and error. Its header also describes the Socket.IO contract (`backend/src/utils/docs.js`).

### Socket.IO events

Connect with the access token: `io(url, { auth: { token } })`. An invalid token is refused with `unauthorized`. Open
sockets per account, connection and subscription rates and message size are capped (`too_many_connections`,
`rate_limited`, `RATE_LIMITED`): the values live in `backend/src/security/limits.js` and are shown on `/docs`.

Client to server:

| Event         | Payload      | Effect                                                                                                         |
| ------------- | ------------ | -------------------------------------------------------------------------------------------------------------- |
| `subscribe`   | `{ roomId }` | Joins the room's events. Ack: `{ ok: true, version }`, or `{ ok: false, code }` (`NOT_FOUND`, `RATE_LIMITED`). |
| `unsubscribe` | `{ roomId }` | Leaves them.                                                                                                   |

Server to client:

| Event                 | Sent to                       | Payload                                 | Client side                                                                                                                                         |
| --------------------- | ----------------------------- | --------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------- |
| `room.changed`        | room subscribers              | `{ roomId, version, change }`           | `queue`: fetch `GET /v1/rooms/{id}/tracks`; `members`: `GET /v1/rooms/{id}/members`; `settings`: `GET /v1/rooms/{id}`; `deleted`: the room is gone. |
| `rooms.changed`       | everyone, or only the owner   | `{ roomId }`                            | A room was created, deleted, or turned public or private: fetch `GET /v1/rooms` again. Sent to the owner only if the room is and was private.       |
| `room.playback`       | room subscribers              | `{ roomId, playback, activeDeviceId }`  | `playback` is the body of `GET /v1/rooms/{id}/playback` (`null` when nothing plays).                                                                |
| `room.playback.stop`  | the device that stops playing | `{ roomId }`                            | The sound of the room moved to another device: stop playing.                                                                                        |
| `friends.changed`     | both users                    | `{ userId, status }`                    | Fetch `GET /v1/friends` and `GET /v1/friends/requests` again.                                                                                       |
| `delegations.changed` | the owner and the friend      | `{ deviceId, ownerId, userId, status }` | Fetch `GET /v1/delegations` or `GET /v1/devices/{id}/delegations` again.                                                                            |

The emitters live in `backend/src/rooms/events.js`, `backend/src/friends/events.js` and
`backend/src/delegation/events.js`; the connection and subscription code in `backend/src/utils/socket.js`.

## Emails

The API sends three emails: address verification at signup, "already registered" when someone signs up with a taken
address, and password reset. Their links point to `APP_BASE_URL/verify-email` and `APP_BASE_URL/reset-password`, small
pages served by the API.

By default, Mailpit catches every email. Its UI, <http://localhost:8025>, only listens on `127.0.0.1`
(`infra/compose.yml`): read the emails, and open their links, on the computer running the stack. With `SMTP_*` set in
`.env`, the emails go out through that server instead. The `make seed` accounts are already verified and need no email.

## Logs

`docker logs -f music-room-api` follows the API. It writes one JSON line per request with the method, the route
pattern (never the real URL), the status and the duration. Each line also carries the client's platform, device model
and app version, read from the `User-Agent` the app sends: `MusicRoom/<version> (<platform>; <model>)`
(`backend/src/logger.js`). Socket connections, subscriptions and disconnections are logged with the same fields
(`backend/src/utils/socket.js`). A browser does not let the web app set its `User-Agent`, so these fields read `unknown`
on the web. Tokens, passwords and request bodies are replaced by `[REDACTED]`.

## Repository layout

```text
.
├── Makefile              every command (make help)
├── .env.example          template of .env
├── backend/              Fastify API
│   ├── src/routes/       REST routes
│   ├── src/db/           pool, migrations, seed
│   └── src/utils/        Socket.IO setup, Swagger, Redis client
├── mobile/               Flutter app (lib/, android/, web/)
├── infra/                compose.yml
└── docs/                 threat model, load report
```

## Security

[docs/threat-model.md](docs/threat-model.md) (in French) lists the realistic attacks, our protection with links to the
code, and what remains. It covers:

- password brute force (Redis rate limits counted before argon2id hashing) and account enumeration (same answers
  whether an account exists or not);
- session theft: 15 min access tokens, single-use refresh tokens with reuse detection, one session per device;
- access to other users' data: rights checked on every request, unguessable UUIDv7 ids;
- injection, oversized payloads, spam and secrets in the logs;
- the accepted risks: HTTP without TLS, spoofable GPS, access token valid up to 15 min after logout, public Swagger.

## Links

- [Threat model](docs/threat-model.md)
- [Load report](docs/load/load-report.md)
- Swagger UI: <http://localhost:3000/docs>
