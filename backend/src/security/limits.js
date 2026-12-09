// Sockets one account holds open on an API instance: phone, tablet, a spare browser tab
export const MAX_SOCKETS_PER_USER = 10;
// Clients only send subscribe and unsubscribe: Socket.IO's default of 1 MB is far too much
export const MAX_SOCKET_MESSAGE_BYTES = 16 * 1024;

// Every limit in one place, so they can be reviewed and tuned together
export const limits = {
  // Contract v1.1: counted per email whether the account exists or not, so a 429 reveals nothing
  resendVerification: { name: 'resend-verification', limit: 1, windowSeconds: 60 },
  // 42 traffic leaves through one public IP: leave room for a whole cluster testing at once
  signup: { name: 'signup', limit: 30, windowSeconds: 60 * 60 },
  // Contract: 5 failed logins per 15 min for one IP + email (password guessing on one account)
  login: { name: 'login', limit: 5, windowSeconds: 15 * 60 },
  // Credential stuffing: one IP trying many emails. Generous, a 42 cluster shares one IP
  loginIp: { name: 'login-ip', limit: 50, windowSeconds: 15 * 60 },
  // Contract: 3 reset requests per hour per email, counted whether the account exists or not
  passwordReset: { name: 'password-reset', limit: 3, windowSeconds: 60 * 60 },
  // Contract: 5 wrong current passwords per 15 min per user (a stolen access token guessing it)
  changePassword: { name: 'change-password', limit: 5, windowSeconds: 15 * 60 },
  // Each search is a Jamendo call on our client ID: typing with debounce stays well below
  trackSearch: { name: 'track-search', limit: 30, windowSeconds: 60 },
  // Prevents an account from spamming friend requests
  friendRequest: { name: 'friend-request', limit: 30, windowSeconds: 60 * 60 },
  // Friend searching
  userSearch: { name: 'user-search', limit: 30, windowSeconds: 60 },
  // Reconnecting is cheap for a phone on bad network, a loop is not
  socketConnect: { name: 'socket-connect', limit: 30, windowSeconds: 60 },
  // Each subscribe is a database read
  socketSubscribe: { name: 'socket-subscribe', limit: 60, windowSeconds: 60 },
  // Only caps the log lines: refusing an IP would also lock out valid users sharing it (42)
  socketRejectedLog: { name: 'socket-rejected-log', limit: 20, windowSeconds: 60 },
  // play / pause / skip / seek
  playbackControl: { name: 'playback-control', limit: 120, windowSeconds: 60 },
  // Threat model: room spam. Free accounts are also capped in rooms owned (users/plan.js)
  roomCreate: { name: 'room-create', limit: 60, windowSeconds: 60 * 60 },
  // Threat model: track spam in a queue. Each add is a DB write and an event to every subscriber.
  // Room for a host filling the queue at the start of a party: one add per second on average
  trackAdd: { name: 'track-add', limit: 60, windowSeconds: 60 },
  // Vote and unvote share it: toggling a vote in a loop floods subscribers with room.changed
  vote: { name: 'vote', limit: 60, windowSeconds: 60 },
  // Plan switches are simulated (no payment): enough to try both plans, not to hammer the route
  planChange: { name: 'plan-change', limit: 20, windowSeconds: 60 * 60 },
};
