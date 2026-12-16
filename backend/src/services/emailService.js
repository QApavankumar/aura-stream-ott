const dns = require('node:dns');
const nodemailer = require('nodemailer');
const env = require('../config/env');

if (typeof dns.setDefaultResultOrder === 'function') {
  dns.setDefaultResultOrder('ipv4first');
}

let customTransport = null;

function setEmailTransport(transport) {
  customTransport = transport;
}

function createSmtpTransport({ port, secure }) {
  return nodemailer.createTransport({
    host: env.smtpHost,
    port,
    secure,
    requireTLS: !secure,
    family: 4,
    connectionTimeout: 7000,
    greetingTimeout: 7000,
    socketTimeout: 10000,
    auth: {
      user: env.smtpUser,
      pass: env.smtpPass,
    },
  });
}

function parseFromAddress(rawFrom) {
  const match = String(rawFrom || '').match(/^(?:"?([^"]*)"?\s*)?<([^>]+)>$/);
  if (match) {
    return { name: (match[1] || env.appName).trim(), email: match[2].trim() };
  }
  return { name: env.appName, email: String(rawFrom || env.smtpUser).trim() };
}

async function sendViaResend(mailOptions) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 10000);
  try {
    const res = await fetch('https://api.resend.com/emails', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${env.resendApiKey}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        from: mailOptions.from,
        to: [mailOptions.to],
        subject: mailOptions.subject,
        text: mailOptions.text,
        html: mailOptions.html,
      }),
      signal: controller.signal,
    });
    if (!res.ok) {
      const errText = await res.text().catch(() => '');
      throw new Error(`Resend API error (${res.status}): ${errText}`);
    }
  } finally {
    clearTimeout(timer);
  }
}

async function sendViaBrevo(mailOptions) {
  const sender = parseFromAddress(mailOptions.from);
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 10000);
  try {
    const res = await fetch('https://api.brevo.com/v3/smtp/email', {
      method: 'POST',
      headers: {
        'api-key': env.brevoApiKey,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        sender,
        to: [{ email: mailOptions.to }],
        subject: mailOptions.subject,
        textContent: mailOptions.text,
        htmlContent: mailOptions.html,
      }),
      signal: controller.signal,
    });
    if (!res.ok) {
      const errText = await res.text().catch(() => '');
      throw new Error(`Brevo API error (${res.status}): ${errText}`);
    }
  } finally {
    clearTimeout(timer);
  }
}

async function dispatchEmail(mailOptions) {
  if (customTransport) {
    await customTransport.sendMail(mailOptions);
    return;
  }

  if (env.resendApiKey) {
    await sendViaResend(mailOptions);
    return;
  }

  if (env.brevoApiKey) {
    await sendViaBrevo(mailOptions);
    return;
  }

  if (!env.smtpUser || !env.smtpPass) {
    throw new Error(
      'Email service is not configured. Set RESEND_API_KEY, BREVO_API_KEY, or SMTP_USER/SMTP_PASS.'
    );
  }

  try {
    const primary = createSmtpTransport({
      port: env.smtpPort,
      secure: env.smtpSecure,
    });
    await primary.sendMail(mailOptions);
  } catch (primaryErr) {
    // Fallback between SSL port 465 and STARTTLS port 587 on cloud networks
    const altPort = env.smtpPort === 465 ? 587 : 465;
    const altSecure = altPort === 465;
    try {
      const fallback = createSmtpTransport({
        port: altPort,
        secure: altSecure,
      });
      await fallback.sendMail(mailOptions);
    } catch (fallbackErr) {
      throw new Error(
        `SMTP failed on port ${env.smtpPort} (${primaryErr.message}) and port ${altPort} (${fallbackErr.message})`
      );
    }
  }
}

function buildOtpHtml({ heading, intro, otp, expiryMinutes }) {
  return `
    <div style="font-family:Inter,Arial,sans-serif;background:#000000;color:#ffffff;padding:32px;max-width:520px;margin:0 auto;border:1px solid #27272a;border-radius:12px;">
      <div style="font-size:20px;font-weight:800;letter-spacing:3px;color:#ffffff;margin-bottom:24px;">
        ${env.appName.toUpperCase()}
      </div>
      <h2 style="margin:0 0 12px 0;font-size:20px;color:#ffffff;">${heading}</h2>
      <p style="margin:0 0 24px 0;font-size:14px;line-height:1.6;color:#a1a1aa;">${intro}</p>
      <div style="background:#111114;border:1px solid #27272a;border-radius:10px;padding:18px;text-align:center;margin-bottom:24px;">
        <span style="font-size:32px;font-weight:800;letter-spacing:8px;color:#ffffff;">${otp}</span>
      </div>
      <p style="margin:0 0 8px 0;font-size:13px;color:#a1a1aa;">
        This code expires in <strong style="color:#ffffff;">${expiryMinutes} minutes</strong> and can only be used once.
      </p>
      <p style="margin:0;font-size:12px;color:#71717a;">
        If you did not request this email, you can safely ignore it.
      </p>
    </div>
  `;
}

async function sendSignupVerificationEmail({ to, fullName, otp }) {
  const safeName = String(fullName || 'Streamer').replace(/[<>]/g, '');
  await dispatchEmail({
    from: env.smtpFrom,
    to,
    subject: `${env.appName} — Verify your email address`,
    text: `Hi ${safeName},\n\nYour ${env.appName} verification code is: ${otp}\n\nThis code expires in ${env.otpExpiryMinutes} minutes and can only be used once.`,
    html: buildOtpHtml({
      heading: 'Verify your email address',
      intro: `Hi ${safeName}, use the 6-digit verification code below to activate your ${env.appName} account.`,
      otp,
      expiryMinutes: env.otpExpiryMinutes,
    }),
  });
}

async function sendPasswordResetEmail({ to, fullName, otp }) {
  const safeName = String(fullName || 'Streamer').replace(/[<>]/g, '');
  await dispatchEmail({
    from: env.smtpFrom,
    to,
    subject: `${env.appName} — Password reset code`,
    text: `Hi ${safeName},\n\nYour ${env.appName} password reset code is: ${otp}\n\nThis code expires in ${env.otpExpiryMinutes} minutes and can only be used once.`,
    html: buildOtpHtml({
      heading: 'Reset your password',
      intro: `Hi ${safeName}, enter the 6-digit security code below to verify your password reset request for ${env.appName}.`,
      otp,
      expiryMinutes: env.otpExpiryMinutes,
    }),
  });
}

module.exports = {
  setEmailTransport,
  sendSignupVerificationEmail,
  sendPasswordResetEmail,
};
