const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const USERNAME_REGEX = /^[a-zA-Z0-9_]{3,30}$/;
const OTP_REGEX = /^\d{6}$/;

function validateEmail(email) {
  const val = String(email || '').trim().toLowerCase();
  if (!val) return { valid: false, message: 'Email address is required.' };
  if (val.length > 254 || !EMAIL_REGEX.test(val)) {
    return { valid: false, message: 'Please provide a valid email address.' };
  }
  return { valid: true, value: val };
}

function validateUsername(username) {
  const val = String(username || '').trim();
  if (!val) return { valid: false, message: 'Username is required.' };
  if (!USERNAME_REGEX.test(val)) {
    return {
      valid: false,
      message:
        'Username must be 3–30 characters and contain only letters, numbers, or underscores.',
    };
  }
  return { valid: true, value: val };
}

function validateFullName(fullName) {
  const val = String(fullName || '').trim();
  if (!val || val.length < 2) {
    return {
      valid: false,
      message: 'Full name must be at least 2 characters.',
    };
  }
  if (val.length > 100) {
    return {
      valid: false,
      message: 'Full name must be 100 characters or fewer.',
    };
  }
  return { valid: true, value: val };
}

function validatePasswordStrength(password) {
  const val = String(password || '');
  if (val.length < 8) {
    return {
      valid: false,
      message: 'Password must be at least 8 characters long.',
    };
  }
  if (!/[A-Z]/.test(val)) {
    return {
      valid: false,
      message: 'Password must contain at least one uppercase letter.',
    };
  }
  if (!/[a-z]/.test(val)) {
    return {
      valid: false,
      message: 'Password must contain at least one lowercase letter.',
    };
  }
  if (!/\d/.test(val)) {
    return {
      valid: false,
      message: 'Password must contain at least one number.',
    };
  }
  if (!/[!@#$%^&*(),.?":{}|<>_\-+=/\\[\]~`]/.test(val)) {
    return {
      valid: false,
      message: 'Password must contain at least one special character.',
    };
  }
  return { valid: true, value: val };
}

function validateOtpCode(otp) {
  const val = String(otp || '').trim();
  if (!OTP_REGEX.test(val)) {
    return {
      valid: false,
      message: 'Verification code must be a 6-digit number.',
    };
  }
  return { valid: true, value: val };
}

module.exports = {
  validateEmail,
  validateUsername,
  validateFullName,
  validatePasswordStrength,
  validateOtpCode,
};
