const assert = require("node:assert/strict");
const test = require("node:test");

const { createMailer } = require("../services/mailer");

const ENV = { SMTP_HOST: "smtp.example.com", SMTP_USER: "noreply@example.com", SMTP_PASSWORD: "secret" };

test("the mailer is disabled without SMTP_HOST and rejects incomplete settings", () => {
    assert.equal(createMailer({}), null);
    assert.throws(() => createMailer({ ...ENV, SMTP_PASSWORD: "" }), /SMTP_USER and SMTP_PASSWORD/);
    assert.throws(() => createMailer({ SMTP_HOST: ENV.SMTP_HOST }), /MAIL_FROM/);
    assert.throws(() => createMailer({ ...ENV, SMTP_PORT: "abc" }), /SMTP_PORT/);
});

test("verification codes are sent over an encrypted SMTP connection", async () => {
    const messages = [];
    const transports = [];
    const createTransport = (options) => {
        transports.push(options);
        return { sendMail: async (message) => { messages.push(message); } };
    };
    await createMailer(ENV, createTransport).sendVerificationCode({
        to: "pilot@example.com", username: "pilot", code: "012345", expiresInMinutes: 10,
    });
    createMailer({ ...ENV, SMTP_PORT: "465" }, createTransport);

    assert.equal(transports[0].port, 587);
    assert.equal(transports[0].requireTLS, true);
    assert.equal(transports[1].secure, true);
    assert.equal(messages[0].from, ENV.SMTP_USER);
    assert.equal(messages[0].to.address, "pilot@example.com");
    assert.match(messages[0].text, /012345/);
});
