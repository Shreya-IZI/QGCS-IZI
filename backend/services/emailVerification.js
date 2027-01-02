const { createEmailCodes } = require("./emailCodes");

// Accounts created before email verification existed have no emailVerified field and stay valid.
function needsVerification(user) {
    return user.emailVerified === false;
}

function createEmailVerification({ User, mailer, secret }) {
    const codes = createEmailCodes({
        User,
        secret,
        purpose: "email-verification",
        field: "emailVerification",
        accountFilter: { emailVerified: false },
        deliver: (message) => mailer.sendVerificationCode(message),
    });

    // Resolves to the verified user, or null when the code is wrong, expired or used up.
    async function verifyCode(user, code) {
        const match = await codes.checkCode(user, code);
        if (!match) {
            return null;
        }
        // Matching the password again rejects an account replaced by a newer registration
        return User.findOneAndUpdate({ ...match, passwordHash: user.passwordHash }, {
            $set: { emailVerified: true },
            $unset: { emailVerification: 1 },
        }, { returnDocument: "after" });
    }

    return {
        enabled: Boolean(mailer),
        retryAfterSeconds: codes.retryAfterSeconds,
        sendCode: codes.sendCode,
        verifyCode,
    };
}

module.exports = { createEmailVerification, needsVerification };
