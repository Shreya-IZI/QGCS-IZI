const bcrypt = require("bcryptjs");
const express = require("express");
const jwt = require("jsonwebtoken");

const { createEmailVerification, needsVerification } = require("../services/emailVerification");
const { createPasswordReset } = require("../services/passwordReset");

const USERNAME_PATTERN = /^[a-zA-Z0-9._-]{3,32}$/;
const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const PASSWORD_MIN_LENGTH = 12;
const CODE_PATTERN = /^\d{6}$/;
const UNVERIFIED_ACCOUNT_TTL_MS = 24 * 60 * 60 * 1000;

function safeUser(user) {
    const rpcNumbers = Array.isArray(user.rpcNumbers) && user.rpcNumbers.length > 0
        ? user.rpcNumbers
        : (user.rpcNumber ? [user.rpcNumber] : []);
    return {
        id: user._id.toString(),
        username: user.username,
        email: user.email,
        emailVerified: !needsVerification(user),
        role: user.role || "user",
        status: user.status || "active",
        rpcNumber: rpcNumbers[0] || "",
        rpcNumbers,
        uinNumber: user.uinNumber || "",
        certificationStatus: user.certificationStatus || "unverified",
        certificationVerifiedAt: user.certificationVerifiedAt instanceof Date
            ? user.certificationVerifiedAt.toISOString()
            : null,
        editRequestStatus: user.editRequestStatus || "none",
    };
}

function isValidPassword(password) {
    return password.length >= PASSWORD_MIN_LENGTH && password.length <= 128;
}

function createAuthRouter({ User, jwtSecret, mailer, settings }) {
    const router = express.Router();
    const verification = createEmailVerification({ User, mailer, secret: jwtSecret });
    const passwordReset = createPasswordReset({ User, mailer, secret: jwtSecret });

    function signIn(user) {
        const token = jwt.sign({}, jwtSecret, { subject: user._id.toString(), expiresIn: "8h" });
        return { token, user: safeUser(user) };
    }

    async function findByCredentials(body) {
        const identifier = typeof body?.identifier === "string" ? body.identifier.trim().toLowerCase() : "";
        const password = typeof body?.password === "string" ? body.password : "";
        if (!identifier || !password) {
            return { status: 400, message: "Enter your username or email and password." };
        }
        const user = await User.findOne({
            $or: [{ username: identifier }, { email: identifier }],
        }).select("+passwordHash +emailVerification");
        if (!user || !(await bcrypt.compare(password, user.passwordHash))) {
            return { status: 401, message: "The username/email or password is incorrect." };
        }
        if (user.status === "suspended") {
            return { status: 403, message: "Your account has been suspended. Contact an administrator." };
        }
        return { user };
    }

    function verificationPending(user, extra) {
        return {
            verificationRequired: true,
            email: user.email,
            retryAfterSeconds: verification.retryAfterSeconds(user),
            ...extra,
        };
    }

    async function sendCodeAndRespond(user, res) {
        const sent = await verification.sendCode(user);
        return res.status(202).json(verificationPending(user, {
            emailSent: sent,
            retryAfterSeconds: sent ? 60 : 0,
            message: sent
                ? `A 6-digit code was sent to ${user.email}.`
                : "The verification email could not be sent. Check the address and try sending it again.",
        }));
    }

    // An unverified account may be replaced by its creator, or by anyone once it has been abandoned.
    async function canReplace(account, password) {
        if (!needsVerification(account) || account.status === "suspended") {
            return false;
        }
        return Date.now() - account.createdAt.getTime() > UNVERIFIED_ACCOUNT_TTL_MS
            || bcrypt.compare(password, account.passwordHash);
    }

    router.post("/register", async (req, res) => {
        const username = typeof req.body?.username === "string" ? req.body.username.trim().toLowerCase() : "";
        const email = typeof req.body?.email === "string" ? req.body.email.trim().toLowerCase() : "";
        const password = typeof req.body?.password === "string" ? req.body.password : "";

        if (!USERNAME_PATTERN.test(username)) {
            return res.status(400).json({
                message: "Username must be 3–32 characters and contain only letters, numbers, dots, underscores, or hyphens.",
            });
        }
        if (email.length > 254 || !EMAIL_PATTERN.test(email)) {
            return res.status(400).json({ message: "Enter a valid email address." });
        }
        if (!isValidPassword(password)) {
            return res.status(400).json({ message: "Password must be between 12 and 128 characters." });
        }

        if (!(await settings.get()).allowRegistration) {
            return res.status(403).json({ message: "New accounts are turned off. Contact an administrator." });
        }
        if (!verification.enabled) {
            return res.status(503).json({
                message: "New accounts cannot be created because verification email is not set up on the server.",
            });
        }

        const conflict = { message: "That username or email is already registered." };
        const fields = "+passwordHash +emailVerification";
        const byEmail = await User.findOne({ email }).select(fields);
        const byUsername = await User.findOne({ username }).select(fields);
        // Nobody has proved ownership of an unverified email, so it must not block the real owner
        if (byEmail && (!needsVerification(byEmail) || byEmail.status === "suspended")) {
            return res.status(409).json(conflict);
        }
        const usernameIsSeparate = byUsername && String(byUsername._id) !== String(byEmail?._id);
        if (usernameIsSeparate && !(await canReplace(byUsername, password))) {
            return res.status(409).json(conflict);
        }

        const pending = byEmail || byUsername;
        const waitSeconds = pending ? verification.retryAfterSeconds(pending) : 0;
        if (waitSeconds > 0) {
            return res.status(429).json({
                message: `A code was sent recently. Try again in ${waitSeconds} seconds.`,
                retryAfterSeconds: waitSeconds,
            });
        }

        const passwordHash = await bcrypt.hash(password, 12);
        let user;
        try {
            if (byEmail && usernameIsSeparate) {
                await User.deleteOne({ _id: byUsername._id, emailVerified: false });
            }
            user = pending
                ? await User.findOneAndUpdate(
                    { _id: pending._id, emailVerified: false },
                    { $set: { username, email, passwordHash } },
                    { returnDocument: "after" },
                ).select(fields)
                : await User.create({ username, email, passwordHash, emailVerified: false });
        } catch (error) {
            if (error?.code === 11000) {
                return res.status(409).json(conflict);
            }
            throw error;
        }
        if (!user) {
            return res.status(409).json(conflict);
        }

        return sendCodeAndRespond(user, res);
    });

    router.post("/verify-email", async (req, res) => {
        const code = typeof req.body?.code === "string" ? req.body.code.trim() : "";
        if (!CODE_PATTERN.test(code)) {
            return res.status(400).json({ message: "Enter the 6-digit code from the email." });
        }
        const { user, status, message } = await findByCredentials(req.body);
        if (!user) {
            return res.status(status).json({ message });
        }
        if (!needsVerification(user)) {
            return res.json(signIn(user));
        }

        const verifiedUser = await verification.verifyCode(user, code);
        if (!verifiedUser) {
            return res.status(400).json({
                message: "That code is incorrect or has expired. Check the latest email or request a new code.",
            });
        }
        return res.json(signIn(verifiedUser));
    });

    router.post("/resend-code", async (req, res) => {
        const { user, status, message } = await findByCredentials(req.body);
        if (!user) {
            return res.status(status).json({ message });
        }
        if (!needsVerification(user)) {
            return res.status(409).json({ message: "This email is already verified. Sign in to continue." });
        }
        if (!verification.enabled) {
            return res.status(503).json({ message: "Verification email is not set up on the server." });
        }
        const waitSeconds = verification.retryAfterSeconds(user);
        if (waitSeconds > 0) {
            return res.status(429).json(verificationPending(user, {
                message: `A code was sent recently. Try again in ${waitSeconds} seconds.`,
            }));
        }
        return sendCodeAndRespond(user, res);
    });

    router.post("/login", async (req, res) => {
        const { user, status, message } = await findByCredentials(req.body);
        if (!user) {
            return res.status(status).json({ message });
        }
        if (needsVerification(user)) {
            return res.status(403).json(verificationPending(user, {
                message: "Verify your email address before signing in.",
            }));
        }
        return res.json(signIn(user));
    });

    router.post("/forgot-password", async (req, res) => {
        const identifier = typeof req.body?.identifier === "string" ? req.body.identifier.trim().toLowerCase() : "";
        if (!identifier) {
            return res.status(400).json({ message: "Enter your username or email." });
        }
        if (!passwordReset.enabled) {
            return res.status(503).json({ message: "Email is not set up on the server. Contact an administrator." });
        }
        // Answered before the lookup so that neither the reply nor its timing shows whether the account exists
        res.status(202).json({
            resetRequested: true,
            message: "If that account exists, a 6-digit code was sent to its email address.",
        });
        try {
            const user = await User.findOne({ $or: [{ username: identifier }, { email: identifier }] })
                .select("+passwordReset");
            if (user && passwordReset.retryAfterSeconds(user) === 0) {
                await passwordReset.sendCode(user);
            }
        } catch (error) {
            console.error(`Password reset could not be started (${error?.name || "UnknownError"}).`);
        }
    });

    router.post("/reset-password", async (req, res) => {
        const identifier = typeof req.body?.identifier === "string" ? req.body.identifier.trim().toLowerCase() : "";
        const code = typeof req.body?.code === "string" ? req.body.code.trim() : "";
        const password = typeof req.body?.password === "string" ? req.body.password : "";
        if (!identifier || !CODE_PATTERN.test(code)) {
            return res.status(400).json({ message: "Enter the 6-digit code from the email." });
        }
        if (!isValidPassword(password)) {
            return res.status(400).json({ message: "Password must be between 12 and 128 characters." });
        }
        const user = await User.findOne({ $or: [{ username: identifier }, { email: identifier }] });
        const updated = user && await passwordReset.resetPassword(user, code, () => bcrypt.hash(password, 12));
        if (!updated) {
            return res.status(400).json({
                message: "That code is incorrect or has expired. Check the latest email or request a new code.",
            });
        }
        return res.json(signIn(updated));
    });

    return router;
}

module.exports = { createAuthRouter };
