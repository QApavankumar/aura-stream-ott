const nodemailer = require('nodemailer');
const env = require('../config/env');

let customTransport = null;

function setEmailTransport(transport) {
  customTransport = transport;
}

function getTransport() {
  if (customTransport) return customTransport;
  if (!env.smtpUser || !env.smtpPass) {
    throw new Error(
      'SMTP email service is not configured. Set SMTP_USER and SMTP_PASS in backend/.env.'
    );
  }
  return nodemailer.createTransport({
    host: env.smtpHost,
    port: env.smtpPort,
    secure: env.smtpSecure,
    auth: {
      user: env.smtpUser,
      pass: env.smtpPass,
    },
  });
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
  const transporter = getTransport();
  const safeName = String(fullName || 'Streamer').replace(/[<>]/g, '');
  await transporter.sendMail({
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
  const transporter = getTransport();
  const safeName = String(fullName || 'Streamer').replace(/[<>]/g, '');
  await transporter.sendMail({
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
