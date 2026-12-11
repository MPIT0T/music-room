// Email contents (text + HTML). User input is escaped so it cannot inject markup.

export function escapeHtml(value) {
  const entities = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' };
  return String(value).replace(/[&<>"']/g, (c) => entities[c]);
}

function render({ subject, greeting, paragraphs, action }) {
  const text = [greeting, ...paragraphs, action && `${action.label}: ${action.url}`]
    .filter(Boolean)
    .join('\n\n');
  const html = [
    `<p>${escapeHtml(greeting)}</p>`,
    ...paragraphs.map((p) => `<p>${escapeHtml(p)}</p>`),
    action && `<p><a href="${escapeHtml(action.url)}">${escapeHtml(action.label)}</a></p>`,
  ]
    .filter(Boolean)
    .join('\n');
  return { subject, text, html };
}

export function verifyEmail({ displayName, link }) {
  return render({
    subject: 'Confirm your email address',
    greeting: `Hello ${displayName},`,
    paragraphs: [
      'Welcome to Music Room! Confirm your address to be able to log in.',
      'This link expires in 24 hours.',
    ],
    action: { label: 'Confirm my address', url: link },
  });
}

// Sent on sign-up with an existing email, so the API answer does not reveal which emails exist
export function alreadyRegistered() {
  return render({
    subject: 'Sign-up attempt with your address',
    greeting: 'Hello,',
    paragraphs: [
      'Someone (maybe you) tried to create a Music Room account with this address, but you already have one.',
      'If you forgot your password, use "Forgot password" in the app.',
      'If it was not you, ignore this email: your account has not changed.',
    ],
  });
}

export function passwordReset({ link }) {
  return render({
    subject: 'Reset your password',
    greeting: 'Hello,',
    paragraphs: [
      'You asked to reset your Music Room password.',
      'This link expires in 1 hour and works only once.',
      'If it was not you, ignore this email: your password does not change.',
    ],
    action: { label: 'Choose a new password', url: link },
  });
}
