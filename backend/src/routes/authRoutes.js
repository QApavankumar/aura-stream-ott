const express = require('express');
const authController = require('../controllers/authController');
const { requireAuth } = require('../middleware/authMiddleware');
const {
  loginLimiter,
  signupLimiter,
  otpVerifyLimiter,
  forgotPasswordLimiter,
} = require('../middleware/rateLimiters');

const router = express.Router();

// Signup & Email OTP Verification
router.post('/signup', signupLimiter, authController.signup);
router.post('/verify-signup-otp', otpVerifyLimiter, authController.verifySignupOtp);
router.post('/resend-signup-otp', signupLimiter, authController.resendSignupOtp);

// Login, Token Refresh & Logout
router.post('/login', loginLimiter, authController.login);
router.post('/refresh-token', authController.refreshToken);
router.post('/logout', authController.logout);
router.post('/logout-all', requireAuth, authController.logoutAll);

// Forgot Password & Password Reset
router.post('/forgot-password', forgotPasswordLimiter, authController.forgotPassword);
router.post('/verify-reset-otp', otpVerifyLimiter, authController.verifyResetOtp);
router.post('/reset-password', otpVerifyLimiter, authController.resetPassword);

module.exports = router;
