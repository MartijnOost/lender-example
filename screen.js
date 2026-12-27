// The settings of the Mifos screen, and a line on every page that says this is an example.
// Caddy gives this file to the browser in the place of the screen's own assets/env.js.
(function (window) {
  var own = window.location.origin
  window.env = {
    fineractApiUrls: own, fineractApiUrl: own, fineractPlatformTenantId: "default", defaultLanguage: "en-US",
    minPasswordLength: "12", sessionIdleTimeout: "1800000", displayTenantSelector: "false", allowServerSwitch: "false", displayBackEndInfo: "false",
  }
  window.addEventListener("DOMContentLoaded", function () {
    // The first page shows real people and tells what the makers of the screen do. This lender is not theirs.
    var style = document.createElement("style")
    style.textContent = ".cover{background:#1f3a5f !important}.cover .cover-content > *{display:none !important}" +
      ".cover .cover-content::after{content:'Example Lending\\A A made-up lender';white-space:pre-line;color:#fff;font:500 32px/1.5 Roboto,Arial,sans-serif;text-align:center}"
    document.head.appendChild(style)
    var line = document.createElement("div")
    line.textContent = "Example only: a made-up lender with made-up customers, on real software (Apache Fineract with the Mifos screen)."
    line.setAttribute("role", "note")
    line.style.cssText = "position:fixed;left:0;right:0;bottom:0;z-index:99999;padding:8px 16px;background:#fff3cd;color:#3d2f00;font:14px/1.4 Roboto,Arial,sans-serif;text-align:center;border-top:1px solid #d9b84a;pointer-events:none"
    document.body.appendChild(line)
  })
})(window)
