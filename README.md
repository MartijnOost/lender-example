# lender-example

A made-up lender, "Example Lending", on real and running software: [Apache Fineract](https://github.com/apache/fineract) with the [Mifos screen](https://github.com/openMF/web-app). The company, its customers and their loans are invented. It is an example of [transformAItive](https://transformaitive.com) and not a client.

It lends to other made-up companies: "pay later" for the customers of a shop, and van loans for a courier.

## Where

- https://lender.transformaitive.com, with Fineract's own sign-in in front
- https://lender.transformaitive.com/_status.txt says what the server did last

The server stands on Microsoft Azure. It looks at `main` here every minute and does what `update.sh` says. No key to Azure is kept here: Azure knows the job `Server` of this repository, and lets it do three things on this one server.

## Start it

In [Azure's Cloud Shell](https://shell.azure.com), choose Bash:

```
[ -d lender-example ] || git clone https://github.com/MartijnOost/lender-example; git -C lender-example pull -q; bash lender-example/azure.sh start
```

Instead of `start`: `ready` (what did the server do last), `logins` (shows the logins, in that window only), `visitor` (shows the login for visitors; `visitor new` gives it a new password), `remove` (takes everything away). It costs $38 to $42 a month at list price, before VAT (December 2026), depending on which server Azure has room for.

## The files

| File | What |
|---|---|
| `azure.sh` | Makes, shows and removes the server. Run by hand |
| `.github/workflows/server.yml` | Gives the server a new `server.sh`, restarts it or renews the visitors' login, without a password or key |
| `after.sh` | Looks whether the server is well after that |
| `server.sh` | Runs once on a new server: Docker, this repository, and a look at it every minute |
| `update.sh` | What the server then does, every minute, only when something changed |
| `lender.py` | Replaces the well-known first passwords, then makes the logins, customers, products and loans |
| `Caddyfile` | The web address: what is open and what is not |
| `screen.js` | The settings of the screen, and the line that says it is an example |

## Visitors

`example-visitor` may only look. Its rights in Fineract are for reading, but Fineract lets every login change its own password, and one visitor would lock out the others with that. So the web address (`Caddyfile`) stops everything from this login that is not reading. After every change here the server tries that itself, and the status page says what came out.

### An account of their own

A visitor who asks on the sandbox page gets a mail with a link that works once, for one day. It opens `/welcome` here (`door.py`, `welcome.html`), where they choose a password. The account has their own mail address, can only look, and is removed after 30 days; a new link gives a new password. `door.py` asks the mail service of transformaitive.com whose link it is (`/s/sandbox/whose`) and tells it when it was used. No address or password is in this repository, on the status page or in a log.

Every login here may read the list of users, and Fineract keeps the name of a removed user. So the mail address never goes into Fineract: the account is called `visitor-` with twelve letters and digits, and `door.py` puts that name in the place of the address at sign-in. The key for that is on the server only.

Only the made-up company's own people may change something through the web address. A new member of staff has to be added to the `Caddyfile`.

## The logins

Made at random on the server, and kept there in a file only its owner can read.

| Login | May |
|---|---|
| `mifos` | everything |
| `example-manager` | see everything; approve, pay out and write off loans |
| `example-officer` | see everything; make customers and loan requests, record repayments |
| `example-visitor` | look at everything and change nothing. One login for all visitors, given to who asks for it |
| `example-shop` | ask for a loan and look at loans. Meant for a system or an agent: the screen does not open its customer pages for it |

Fineract is a project of the Apache Software Foundation and Mifos of the Mifos Initiative. Neither has anything to do with this example. Their software is used as it is and not copied here.
