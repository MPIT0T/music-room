// Sends an email without awaiting it: the HTTP answer must not depend on SMTP speed or failures
export function sendInBackground(request, sending, what) {
  sending.catch((err) =>
    request.log.error({ code: err.code, responseCode: err.responseCode }, `${what} email failed`),
  );
}
