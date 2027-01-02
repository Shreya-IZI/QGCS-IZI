const nodemailer = require("nodemailer");

const LOOPBACK_HOSTS = new Set(["127.0.0.1", "localhost", "::1"]);

function formatUtc(time) {
    return `${time.toISOString().slice(0, 19).replace("T", " ")} UTC`;
}

// Returns null when SMTP is not configured, so that registration can be refused instead of
// creating accounts that can never be verified.
function createMailer(env = process.env, createTransport = nodemailer.createTransport) {
    const { SMTP_HOST: host, SMTP_USER: user, SMTP_PASSWORD: pass, MAIL_FROM: from } = env;
    if (!host) {
        return null;
    }
    if (Boolean(user) !== Boolean(pass)) {
        throw new Error("Set both SMTP_USER and SMTP_PASSWORD, or leave both empty.");
    }
    const sender = from || user;
    if (!sender) {
        throw new Error("Set MAIL_FROM to the address that verification emails are sent from.");
    }
    const port = Number(env.SMTP_PORT || 587);
    if (!Number.isInteger(port) || port < 1 || port > 65535) {
        throw new Error("SMTP_PORT must be an integer between 1 and 65535.");
    }

    const transport = createTransport({
        host,
        port,
        secure: port === 465,
        requireTLS: port !== 465 && !LOOPBACK_HOSTS.has(host),
        auth: user ? { user, pass } : undefined,
        connectionTimeout: 10000,
        greetingTimeout: 10000,
        // Long enough for the mail server to accept a large attachment
        socketTimeout: 60000,
    });

    async function send(to, subject, lines, attachments = []) {
        await transport.sendMail({
            from: sender,
            to: { name: "", address: to },
            subject,
            text: lines.join("\n"),
            attachments,
        });
    }

    return {
        sendVerificationCode: ({ to, username, code, expiresInMinutes }) => send(to, "Your IZI GCS verification code", [
            `Hello ${username},`,
            "",
            `Your IZI GCS verification code is: ${code}`,
            "",
            `Enter it in IZI GCS within ${expiresInMinutes} minutes to finish creating your account.`,
            "If you did not request this, you can ignore this email.",
        ]),
        sendCriticalAlert: ({ to, title, message, pilot, droneName, position, time }) => send(to, `Critical alert: ${title}`, [
            message,
            "",
            `Pilot: ${pilot}`,
            `Drone: ${droneName}`,
            `Time: ${formatUtc(time)}`,
            `Location: https://www.google.com/maps?q=${position.lat.toFixed(6)},${position.lng.toFixed(6)}`,
            "",
            "You receive this as an IZI GCS administrator. Alert emails can be turned off in the admin Settings page.",
        ]),
        sendFlightLogs: ({ to, username, missionName, completedAt, attachments, tooLarge, missingFormats }) => send(to, `Flight logs: ${missionName}`, [
            `Hello ${username},`,
            "",
            `Your mission "${missionName}" was completed on ${formatUtc(completedAt)}.`,
            ...(attachments.length > 0 ? ["", "Attached flight logs:", ...attachments.map(({ filename }) => `- ${filename}`)] : []),
            ...(tooLarge.length > 0 ? [
                "",
                "Too large to send by email:",
                ...tooLarge.map(({ name, size }) => `- ${name} (${(size / 1024 / 1024).toFixed(1)} MB)`),
                "You can download them in IZI GCS after signing in.",
            ] : []),
            ...(missingFormats.length > 0 ? [
                "",
                `The ${missingFormats.join(" and ")} log has not arrived yet. It is sent in another email if it arrives within 7 days.`,
            ] : []),
        ], attachments),
        sendPasswordResetCode: ({ to, username, code, expiresInMinutes }) => send(to, "Reset your IZI GCS password", [
            `Hello ${username},`,
            "",
            `Your IZI GCS password reset code is: ${code}`,
            "",
            `Enter it within ${expiresInMinutes} minutes to choose a new password.`,
            "If you did not request this, ignore this email and do not share the code. Your password stays the same.",
        ]),
    };
}

module.exports = { createMailer };
