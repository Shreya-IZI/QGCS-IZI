const { createEmailCodes } = require("./emailCodes");

function createPasswordReset({ User, mailer, secret }) {
    const codes = createEmailCodes({
        User,
        secret,
        purpose: "password-reset",
        field: "passwordReset",
        // An unverified email proves nothing; those accounts can simply be registered again
        accountFilter: { emailVerified: { $ne: false }, status: { $ne: "suspended" } },
        deliver: (message) => mailer.sendPasswordResetCode(message),
    });

    // Resolves to the updated user, or null when the code is wrong, expired or used up.
    async function resetPassword(user, code, hashPassword) {
        const match = await codes.checkCode(user, code);
        if (!match) {
            return null;
        }
        return User.findOneAndUpdate(match, {
            $set: { passwordHash: await hashPassword(), passwordChangedAt: new Date() },
            $unset: { passwordReset: 1 },
        }, { returnDocument: "after" });
    }

    return {
        enabled: Boolean(mailer),
        retryAfterSeconds: codes.retryAfterSeconds,
        sendCode: codes.sendCode,
        resetPassword,
    };
}

module.exports = { createPasswordReset };
