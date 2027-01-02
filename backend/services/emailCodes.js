const crypto = require("node:crypto");

const CODE_TTL_MINUTES = 10;
const MAX_ATTEMPTS = 5;
const RESEND_COOLDOWN_MS = 60 * 1000;
const SEND_WINDOW_MS = 60 * 60 * 1000;
const MAX_SENDS_PER_WINDOW = 5;

// Emailed 6-digit codes, kept hashed in the user's `field`. Only accounts matching `accountFilter`
// can be sent a code or use one.
function createEmailCodes({ User, secret, purpose, field, accountFilter, deliver }) {
    function hashCode(userId, code) {
        return crypto.createHmac("sha256", secret).update(`${purpose}:${userId}:${code}`).digest("hex");
    }

    // Seconds until another code may be sent to this account; 0 when one may be sent now.
    function retryAfterSeconds(user) {
        const state = user[field];
        if (!state) {
            return 0;
        }
        const now = Date.now();
        const cooldownEnds = state.sentAt ? state.sentAt.getTime() + RESEND_COOLDOWN_MS : 0;
        const windowEnds = state.windowStartedAt && state.sendCount >= MAX_SENDS_PER_WINDOW
            ? state.windowStartedAt.getTime() + SEND_WINDOW_MS
            : 0;
        return Math.max(0, Math.ceil((Math.max(cooldownEnds, windowEnds) - now) / 1000));
    }

    // Returns false when the email could not be sent. The caller checks retryAfterSeconds() first.
    async function sendCode(user) {
        const code = crypto.randomInt(0, 1000000).toString().padStart(6, "0");
        const now = new Date();
        const previous = user[field];
        const sameWindow = previous?.windowStartedAt
            && now.getTime() - previous.windowStartedAt.getTime() < SEND_WINDOW_MS;
        const updated = await User.findOneAndUpdate({ _id: user._id, ...accountFilter }, {
            $set: {
                [field]: {
                    codeHash: hashCode(user._id, code),
                    expiresAt: new Date(now.getTime() + CODE_TTL_MINUTES * 60 * 1000),
                    attempts: 0,
                    sentAt: now,
                    windowStartedAt: sameWindow ? previous.windowStartedAt : now,
                    sendCount: sameWindow ? previous.sendCount + 1 : 1,
                },
            },
        });
        if (!updated) {
            return false;
        }

        try {
            await deliver({
                to: user.email,
                username: user.username,
                code,
                expiresInMinutes: CODE_TTL_MINUTES,
            });
            return true;
        } catch (error) {
            console.error(`The ${purpose} email could not be sent (${error?.code || error?.name || "UnknownError"}).`);
            // Let the user retry immediately after a delivery failure
            await User.findOneAndUpdate({ _id: user._id, ...accountFilter }, {
                $set: { [`${field}.sentAt`]: null },
            });
            return false;
        }
    }

    // Uses up one attempt. Resolves to the filter that the final update must match, so that a code is
    // used only once, or to null when the code is wrong, expired or used up.
    async function checkCode(user, code) {
        // Counting the attempt atomically keeps parallel guesses within the limit
        const claimed = await User.findOneAndUpdate({
            _id: user._id,
            ...accountFilter,
            [`${field}.expiresAt`]: { $gt: new Date() },
            [`${field}.attempts`]: { $lt: MAX_ATTEMPTS },
        }, { $inc: { [`${field}.attempts`]: 1 } }, { returnDocument: "after" }).select(`+${field}`);
        if (!claimed) {
            return null;
        }

        const { codeHash } = claimed[field];
        const expected = Buffer.from(codeHash, "hex");
        const actual = Buffer.from(hashCode(user._id, code), "hex");
        if (expected.length !== actual.length || !crypto.timingSafeEqual(expected, actual)) {
            return null;
        }
        return { _id: user._id, ...accountFilter, [`${field}.codeHash`]: codeHash };
    }

    return { retryAfterSeconds, sendCode, checkCode };
}

module.exports = { createEmailCodes };
