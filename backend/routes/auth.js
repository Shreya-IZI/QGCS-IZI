const bcrypt = require("bcryptjs");
const express = require("express");
const jwt = require("jsonwebtoken");

const USERNAME_PATTERN = /^[a-zA-Z0-9._-]{3,32}$/;
const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const PASSWORD_MIN_LENGTH = 12;

function safeUser(user) {
    const rpcNumbers = Array.isArray(user.rpcNumbers) && user.rpcNumbers.length > 0
        ? user.rpcNumbers
        : (user.rpcNumber ? [user.rpcNumber] : []);
    return {
        id: user._id.toString(),
        username: user.username,
        email: user.email,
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

function createAuthRouter({ User, jwtSecret }) {
    const router = express.Router();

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
        if (password.length < PASSWORD_MIN_LENGTH || password.length > 128) {
            return res.status(400).json({ message: "Password must be between 12 and 128 characters." });
        }

        const existingUser = await User.findOne({ $or: [{ username }, { email }] });
        if (existingUser) {
            return res.status(409).json({ message: "That username or email is already registered." });
        }

        const passwordHash = await bcrypt.hash(password, 12);
        let user;
        try {
            user = await User.create({ username, email, passwordHash });
        } catch (error) {
            if (error?.code === 11000) {
                return res.status(409).json({ message: "That username or email is already registered." });
            }
            throw error;
        }

        const token = jwt.sign({}, jwtSecret, { subject: user._id.toString(), expiresIn: "8h" });
        return res.status(201).json({ token, user: safeUser(user) });
    });

    router.post("/login", async (req, res) => {
        const identifier = typeof req.body?.identifier === "string" ? req.body.identifier.trim().toLowerCase() : "";
        const password = typeof req.body?.password === "string" ? req.body.password : "";
        if (!identifier || !password) {
            return res.status(400).json({ message: "Enter your username or email and password." });
        }

        const user = await User.findOne({
            $or: [{ username: identifier }, { email: identifier }],
        }).select("+passwordHash");
        if (!user || !(await bcrypt.compare(password, user.passwordHash))) {
            return res.status(401).json({ message: "The username/email or password is incorrect." });
        }
        if (user.status === "suspended") {
            return res.status(403).json({ message: "Your account has been suspended. Contact an administrator." });
        }

        const token = jwt.sign({}, jwtSecret, { subject: user._id.toString(), expiresIn: "8h" });
        return res.json({ token, user: safeUser(user) });
    });

    return router;
}

module.exports = { createAuthRouter };
