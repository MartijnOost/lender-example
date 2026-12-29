# Working on lender-example

- This repository is public: no password, no key, no person's address.
- Everything about the company is made up and says so. It is never shown as a client.
- **A merge to `main` is live within a minute:** the server runs `update.sh` from here as root. Read a change with that in mind.
- `update.sh` runs every minute, so running it again must change nothing. It is tried on a local copy first, also going from the version that runs now (`NO_FETCH=1 ADDRESS=localhost MY_ADDRESS=127.0.0.1`, with `SECRETS` in a temporary folder).
- After a merge, read https://lender.transformaitive.com/_status.txt until it says READY with the new version.
- The status page is for anyone: no login, password or name in it.
- Every fresh Fineract has the same well-known password. The web address opens only after `lender.py` has replaced it; keep that order.
- `/_explorer.txt` holds the officer's, manager's and shop's login for the explorer of Harbour, locked with Harbour's public key. The owner's login (`mifos`) never goes in it.
- `example-visitor` is one login for all visitors, given out by Martijn and never put on a page. The Caddyfile stops what it sends that is not reading, because Fineract lets every login change its own password. A new address in Fineract that is asked with POST and only reads (a search) has to be added there. The status page must say "can change nothing" after a merge.
- `/_visitor.txt` hands that login to the mail service (Martijn, 29 December 2026: visitors get it by mail at once), locked with the service's public key in `visitor-key.pem`. The private key stays on AWS. The file is there only while the login has been tried and holds. A new key is a change of that file.
- Claude merges its own pull requests here, once the change has been tried on a local copy (Martijn, 27 December 2026).
- A login is renewed only on a clear 401. Fineract that is slow or down must never lead to new passwords.
- The loans are made once and then left alone, because people work on them. Their dates count from the day they were made.
- The versions are fixed in `update.sh`. A new Fineract changes its database at its first start and cannot go back: try it on a copy, and ask first.
- Behind Caddy, Fineract needs `X-Forwarded-Port 443`, or signing in fails with an error about a port.
- A change to `server.sh` or `azure.sh` reaches the server only when Martijn runs `bash azure.sh start` in Cloud Shell.
- `azure.sh` looks for the lender in all subscriptions this sign-in can see, because Cloud Shell can open in another one (seen on 29 December 2026). It makes a server only when each of them, and the web address, says there is none.
- Anything that costs money, opens the server further or removes data waits for Martijn's yes.
