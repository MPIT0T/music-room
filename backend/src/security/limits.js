// Socket limits, per account and API instance
export const MAX_SOCKETS_PER_USER = 10;
export const MAX_SOCKET_MESSAGE_BYTES = 16 * 1024;

// Every rate limit in one place: `limit` hits per `windowSeconds`, counted per key (email, IP,
// user...). Limits keyed by email count whether the account exists or not, so a 429 reveals nothing.
// IP-based limits stay generous: a whole 42 cluster shares one public IP.
export const limits = {
  resendVerification: { name: 'resend-verification', limit: 1, windowSeconds: 60 },
  signup: { name: 'signup', limit: 30, windowSeconds: 60 * 60 },
  login: { name: 'login', limit: 5, windowSeconds: 15 * 60 },
  loginIp: { name: 'login-ip', limit: 50, windowSeconds: 15 * 60 },
  // Every IP together, so an attacker with many IPs still has a ceiling on one account
  loginEmail: { name: 'login-email', limit: 20, windowSeconds: 15 * 60 },
  passwordReset: { name: 'password-reset', limit: 3, windowSeconds: 60 * 60 },
  changePassword: { name: 'change-password', limit: 5, windowSeconds: 15 * 60 },
  trackSearch: { name: 'track-search', limit: 30, windowSeconds: 60 },
  // Each call asks Jamendo with our key: one user must not drain the quota of everyone
  trackStream: { name: 'track-stream', limit: 60, windowSeconds: 60 },
  friendRequest: { name: 'friend-request', limit: 30, windowSeconds: 60 * 60 },
  userSearch: { name: 'user-search', limit: 30, windowSeconds: 60 },
  socketConnect: { name: 'socket-connect', limit: 30, windowSeconds: 60 },
  socketSubscribe: { name: 'socket-subscribe', limit: 60, windowSeconds: 60 },
  socketRejectedLog: { name: 'socket-rejected-log', limit: 20, windowSeconds: 60 },
  playbackControl: { name: 'playback-control', limit: 120, windowSeconds: 60 },
  roomCreate: { name: 'room-create', limit: 60, windowSeconds: 60 * 60 },
  trackAdd: { name: 'track-add', limit: 60, windowSeconds: 60 },
  vote: { name: 'vote', limit: 60, windowSeconds: 60 },
  planChange: { name: 'plan-change', limit: 20, windowSeconds: 60 * 60 },
};
