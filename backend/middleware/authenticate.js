const jwt = require("jsonwebtoken");

function createAuthenticate(User, jwtSecret) {
    return async function authenticate(req, res, next) {
        const authorization = req.get("authorization") || "";
        const match = /^Bearer\s+(.+)$/i.exec(authorization);
        if (!match) {
            return res.status(401).json({ message: "Sign in to continue." });
        }

        let payload;
        try {
            payload = jwt.verify(match[1], jwtSecret);
        } catch {
            return res.status(401).json({ message: "Your session is invalid or has expired. Sign in again." });
        }

        if (!payload || typeof payload.sub !== "string") {
            return res.status(401).json({ message: "Your session is invalid or has expired. Sign in again." });
        }

        const user = await User.findById(payload.sub);
        const passwordChangedAt = user?.passwordChangedAt ? Math.floor(user.passwordChangedAt.getTime() / 1000) : 0;
        if (!user || payload.iat < passwordChangedAt) {
            return res.status(401).json({ message: "Your session is invalid or has expired. Sign in again." });
        }
        if (user.status === "suspended") {
            return res.status(403).json({ message: "Your account has been suspended. Contact an administrator." });
        }

        req.user = user;
        return next();
    };
}

module.exports = { createAuthenticate };
