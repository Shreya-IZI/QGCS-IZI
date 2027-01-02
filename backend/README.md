# IZI GCS Fleet API

This service provides username/email sign-in, self-registration, and private flight-log storage. User
passwords are hashed with bcrypt. Flight-log files are stored in MongoDB GridFS; each account can list
and download only its own uploads. A protected admin webpage provides account oversight and controls.

## Requirements

- Node.js 20.19 or newer
- MongoDB 6 or newer, reachable from the API host

## Start locally

From this directory:

```sh
npm install
cp .env.example .env
```

Edit `.env` and set `MONGODB_URI` and a private, random `JWT_SECRET` (at least 32 characters). Set the
`SMTP_*` values to a mailbox that can send the account verification codes; without them the API runs, but
refuses new registrations. Then run:

```sh
npm test
npm start
```

The API listens on `127.0.0.1:5001` by default. QGroundControl uses
`QGC_FLEET_API_URL` or defaults to `http://127.0.0.1:5001/api`. Set the same variable in the environment
before launching QGC when the API is hosted elsewhere. Non-loopback API URLs must use HTTPS.

## Admin webpage

Open `http://127.0.0.1:5001/admin/` and sign in with an administrator account. The page supports
searching and filtering accounts, changing user/admin roles, suspending or reactivating accounts, and
deleting accounts. Deleting an account also permanently removes its flight logs, missions, splash
detections and deleted items. The signed-in
administrator cannot change or delete their own account, and at least one active administrator must
remain.

Public registration always creates a regular active user. To establish the first administrator, register
the account normally, then promote it from this directory:

```sh
npm run admin:promote -- admin@example.com
```

This command requires the account to already exist and be active; it does not accept or set a password.
Keep the backend credentials private and run the command only on a trusted machine.

## Hosting

Build the admin page and start the API from the repository root, because the API serves `admin-panel/dist`:

```sh
npm ci --prefix backend && npm ci --include=dev --prefix admin-panel && npm run build --prefix admin-panel
npm start --prefix backend
```

Set `HOST=0.0.0.0`, and `TRUSTED_PROXIES` to the number of proxies the host puts in front of the API. If it is too low,
visitors share one sign-in limit; if it is too high, a visitor can avoid the limit. Some hosts block mail ports 465 and
587; use a mail provider that also accepts another port, such as 2525.

## API

- `GET /api/health` — public; status 200 while the database is connected, otherwise 503.
- `POST /api/auth/register` — `{ "username", "email", "password" }`; passwords must be 12–128 characters.
  Creates an unverified account and emails a 6-digit code.
- `POST /api/auth/verify-email` — `{ "identifier", "password", "code" }`; confirms the email and signs in.
- `POST /api/auth/resend-code` — `{ "identifier", "password" }`; sends a new code.
- `POST /api/auth/forgot-password` — `{ "identifier" }`; emails a reset code. The reply is the same whether or
  not the account exists.
- `POST /api/auth/reset-password` — `{ "identifier", "code", "password" }`; sets the password, signs in, and
  ends all earlier sessions.
- `POST /api/auth/login` — `{ "identifier", "password" }`; `identifier` accepts a username or email.
- `GET /api/fleet/logs` — list the signed-in user's log metadata, and the name and size of logs in Deleted Items.
- `POST /api/fleet/logs` — multipart field `file`, accepting `.tlog`, `.ulg`, `.bin`, or IZI telemetry
  `.csv` files up to the size set in the admin Settings page (500 MB by default). The same file is stored once per account; a repeat returns the existing log.
  A file that is in Deleted Items is refused with status 409 until it is restored or permanently removed.
- `GET /api/fleet/logs/:id/download` — download an owned log.
- `POST /api/fleet/splashes` — multipart report of a detected splash: `detectionId`, `detectedAt`, `size`, optional
  `lat`, `lng`, `distanceM`, `approximate`, `droneName`, and an optional JPEG `photo` up to 15 MB.
- `POST /api/fleet/plan` — save an uploaded plan, or a flown mission when `missionId`, `startedAt` and
  `completedAt` are given; every `missionId` is one record in the admin Mission Management page.
- `GET /api/admin/users` — administrator-only user directory with mission and flight-log counts, filters, and account summary.
- `GET /api/admin/users/:id` — administrator-only; one account with its flight hours, certification and record counts.
- `GET /api/admin/splashes`, `GET /api/admin/splashes/:id/photo` — administrator-only splash detections and photos.
- `GET /api/admin/reports/:type` — administrator-only export of `missions`, `logs` or `flight-hours`. Takes `format`
  (`xlsx` or `pdf`) and optional `userId`, `from`, `to` and `timeZone`.
- `GET /api/admin/deleted-items` — administrator-only; deleted flight logs and missions, kept for 30 days.
  `POST .../:id/restore` puts one back and `DELETE .../:id` removes it permanently.
- `POST /api/admin/users/:id/resend-code` — administrator-only; emails an unverified account a new code.
- `GET /api/admin/users/:id/logs/:logId/missions` — administrator-only; the missions flown while a log was
  recording. A mission's `droneClockOffsetMs` corrects for a ground station clock that differs from GPS time.
- `GET /api/admin/users/:id/logs/:logId/flights` — administrator-only; path, height, speed and battery of each
  flight in a `.tlog`, `.csv` or `.bin` log. The result is stored with the log after the first request.
- `GET` / `PATCH /api/admin/settings` — administrator-only server settings. Old logs are relabelled as
  archived every 6 hours; their files are kept.
- `PATCH /api/admin/users/:id/role` — administrator-only role change (`admin` or `user`).
- `PATCH /api/admin/users/:id/status` — administrator-only account status (`active` or `suspended`).
- `DELETE /api/admin/users/:id` — administrator-only account and flight-log deletion.

Critical alerts (geofence, red zone, and battery at 60% of the alert threshold or lower) are emailed to active
administrators once per incident, unless this is turned off in the admin Settings page.

After a pilot completes a mission, they are emailed its `.csv` and `.bin` logs as `.zip` attachments once both
are uploaded. If one is still missing after 30 minutes, the other is sent first. Logs over about 17 MB
(compressed) are only named in the email. The `emailFlightLogs` setting turns these emails off.

A new account cannot sign in until its email is verified. Codes last 10 minutes and allow 5 attempts; a new
one can be requested after 60 seconds, up to 5 per hour. Accounts created before verification was added stay
valid. QGC keeps the access token in memory only, so the
operator signs in again after restarting the application. Do not commit `.env` or expose `JWT_SECRET`
or MongoDB credentials.
