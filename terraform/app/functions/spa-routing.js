// CloudFront Function, viewer request: the Vue app's routes (/orders, /board, /admin/users, /signed-in) are not files
// in the bucket. A path whose last part has no dot gets the app's index.html; the browser keeps its URL and the Vue
// router shows the page. Paths with a dot (/assets/index-3F2C1AB.js, /favicon.svg) are files: left as they are.
// /api/* never comes here: that behavior goes to the Gateway (frontend.tf).
// Runtime cloudfront-js-2.0: plain JavaScript, no imports, a few milliseconds at most.
function handler(event) {
  var request = event.request;
  var lastPart = request.uri.split("/").pop();

  if (lastPart.indexOf(".") === -1) {
    request.uri = "/index.html";
  }

  return request;
}
