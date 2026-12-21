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

Edit `.env` and set `MONGODB_URI` and a private, random `JWT_SECRET` (at least 32 characters). Then run:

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
deleting accounts. Deleting an account also permanently removes its GridFS flight logs. The signed-in
administrator cannot change or delete their own account, and at least one active administrator must
remain.

Public registration always creates a regular active user. To establish the first administrator, register
the account normally, then promote it from this directory:

```sh
npm run admin:promote -- admin@example.com
```

This command requires the account to already exist and be active; it does not accept or set a password.
Keep the backend credentials private and run the command only on a trusted machine.

## API

- `POST /api/auth/register` — `{ "username", "email", "password" }`; passwords must be 12–128 characters.
- `POST /api/auth/login` — `{ "identifier", "password" }`; `identifier` accepts a username or email.
- `GET /api/fleet/logs` — list the signed-in user's log metadata.
- `POST /api/fleet/logs` — multipart field `file`, accepting `.tlog`, `.ulg`, or `.bin` files up to 500 MB.
- `GET /api/fleet/logs/:id/download` — download an owned log.
- `GET /api/admin/users` — administrator-only user directory, filters, and account summary.
- `PATCH /api/admin/users/:id/role` — administrator-only role change (`admin` or `user`).
- `PATCH /api/admin/users/:id/status` — administrator-only account status (`active` or `suspended`).
- `DELETE /api/admin/users/:id` — administrator-only account and flight-log deletion.

Registration signs the new account in immediately. QGC keeps the access token in memory only, so the
operator signs in again after restarting the application. Do not commit `.env` or expose `JWT_SECRET`
or MongoDB credentials.
