#!/usr/bin/env python3
"""A made-up lender on Apache Fineract, "Example Lending". The company, its customers and their loans are invented.

  lender.py setup    makes the logins, customers, loan products and loans. What is there already stays; what is missing is made.
  lender.py logins   shows the logins
  lender.py visitor  shows the login for visitors, who may only look
  lender.py renew    gives the visitors' login a new password; the old one stops at once
  lender.py check WEB  tries on https://WEB that a visitor can look and can change nothing
  lender.py lock-visitor KEY  shows the visitors' login, locked for the mail service with the public key in the file KEY
  lender.py lock KEY shows the logins Harbour's explorer uses, locked with the public key in the file KEY

The logins are made here, at random, and kept in one file on the server, readable only by its owner.
"""
import base64, hashlib, hmac, json, os, pathlib, secrets, ssl, subprocess, sys, time, urllib.error, urllib.request
from datetime import date, timedelta

API = os.environ.get("API", "https://localhost:8443/fineract-provider/api/v1")
FILE = pathlib.Path(os.environ.get("LOGINS", "/etc/lender-example/logins.json"))
FIRST = ("mifos", "password")  # what every fresh Fineract starts with; replaced before anything else is made
own = ssl._create_unverified_context() if "localhost" in API else None  # its own certificate, on this machine only
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), urllib.request.HTTPSHandler(context=own))


class Refused(SystemExit):
    def __init__(self, status, said):
        super().__init__(said); self.status = status


def call(who, method, path, body=None):
    key = base64.b64encode(":".join(who).encode()).decode()
    r = urllib.request.Request(API + path, method=method, data=None if body is None else json.dumps(body).encode(), headers={
        "Authorization": "Basic " + key, "Fineract-Platform-TenantId": "default", "Content-Type": "application/json"})
    try:
        with opener.open(r, timeout=60) as a:
            return json.loads(a.read() or b"null")
    except urllib.error.HTTPError as e:
        said = e.read().decode()
        try:
            j = json.loads(said); said = "; ".join(x["defaultUserMessage"] for x in j.get("errors", [])) or j.get("defaultUserMessage") or said
        except (ValueError, KeyError):
            pass
        raise Refused(e.code, f"{method} {path}: {e.code} {said[:500]}")


def password():
    """Fineract wants a capital, a small letter, a digit and a sign, and never the same character twice in a row."""
    while True:
        p = "Ex-" + secrets.token_urlsafe(18) + "7a"
        if all(a.lower() != b.lower() for a, b in zip(p, p[1:])):
            return p


def works(who):
    """Is this login right? Only a clear "I don't know you" is a no: any other trouble stops the run, so that nothing goes on without knowing."""
    try:
        call(who, "GET", "/offices")
    except Refused as e:
        if e.status == 401:
            return False
        if e.status != 403:  # 403: known, but may not see the offices
            raise
    return True


day = lambda ago: (date.today() - timedelta(days=ago)).isoformat()
D = {"dateFormat": "yyyy-MM-dd", "locale": "en"}

# Staff may see everything. Fineract's own customer page asks for something (collateral) that no smaller right gives.
READ = ["ALL_FUNCTIONS_READ"]
ROLES = {
    "officer": ("Loan officer", READ + ["CREATE_CLIENT", "UPDATE_CLIENT", "ACTIVATE_CLIENT", "CREATE_LOAN", "UPDATE_LOAN", "WITHDRAW_LOAN", "REPAYMENT_LOAN", "CREATE_LOANCHARGE", "CREATE_LOANNOTE"]),
    "manager": ("Credit manager", READ + ["CREATE_CLIENT", "UPDATE_CLIENT", "ACTIVATE_CLIENT", "CREATE_LOAN", "UPDATE_LOAN", "WITHDRAW_LOAN", "REPAYMENT_LOAN", "CREATE_LOANCHARGE", "WAIVE_LOANCHARGE", "CREATE_LOANNOTE",
                "APPROVE_LOAN", "APPROVALUNDO_LOAN", "REJECT_LOAN", "DISBURSE_LOAN", "DISBURSALUNDO_LOAN", "ADJUST_LOAN", "WRITEOFF_LOAN", "UNDOWRITEOFF_LOAN", "WAIVEINTERESTPORTION_LOAN", "CLOSE_LOAN", "CLOSE_CLIENT", "REJECT_CLIENT"]),
    # For people who want to look around: one login that many share, and an account of their own
    # for who asks (door.py). The Caddyfile holds them all to looking too.
    "visitor": ("Visitor", READ),
    "shop": ("Partner shop", ["READ_CLIENT", "READ_LOAN", "READ_LOANPRODUCT", "CREATE_LOAN", "WITHDRAW_LOAN"]),
}
CUSTOMERS = [("bistro", "Example Bistro"), ("lunchroom", "Example Lunchroom"), ("caterer", "Example Catering"), ("bakery", "Example Bakery"), ("courier", "Example Couriers")]
OFFICE = "Example Lending (made-up)"
LATER, VAN = "Pay later, 30 days", "Van loan"
# customer, product, amount, submitted so many days ago, how far it goes, what was paid back: (days ago, amount)
LOANS = [
    ("bistro", LATER, 850, 60, "paid out", [(32, 850)]),
    ("bistro", LATER, 1240, 12, "paid out", []),
    ("lunchroom", LATER, 430, 55, "paid out", []),          # late
    ("lunchroom", LATER, 610, 5, "paid out", []),           # got a new one while the first is late
    ("caterer", LATER, 4800, 2, "asked", []),
    ("bakery", LATER, 320, 40, "paid out", [(15, 200)]),    # partly paid, late
    ("courier", VAN, 28000, 200, "paid out", [(168, 858.17), (138, 858.17), (107, 858.17), (77, 858.17), (46, 858.17), (16, 858.17)]),
    ("courier", VAN, 34500, 3, "approved", []),
]


def terms(p):
    return {k: p[k] for k in ("repaymentEvery", "repaymentFrequencyType", "numberOfRepayments", "interestRatePerPeriod", "amortizationType", "interestType", "interestCalculationPeriodType", "transactionProcessingStrategyCode")} | {
        "loanTermFrequency": p["numberOfRepayments"] * p["repaymentEvery"], "loanTermFrequencyType": p["repaymentFrequencyType"]}


def product(name, short, top, least, usual, rate, **more):
    return {"name": name, "shortName": short, "currencyCode": "EUR", "digitsAfterDecimal": 2, "inMultiplesOf": 0, "minPrincipal": least, "principal": usual, "maxPrincipal": top,
            "interestRatePerPeriod": rate, "interestRateFrequencyType": 3, "amortizationType": 1, "interestType": 0, "interestCalculationPeriodType": 1, "transactionProcessingStrategyCode": "mifos-standard-strategy",
            "isInterestRecalculationEnabled": False, "daysInYearType": 365, "daysInMonthType": 1, "accountingRule": 1, "loanScheduleType": "CUMULATIVE", **more, **D}


PRODUCTS = [product(LATER, "PL30", 5000, 50, 500, 0, repaymentEvery=30, repaymentFrequencyType=0, numberOfRepayments=1),
            product(VAN, "VAN", 60000, 5000, 25000, 6.5, repaymentEvery=1, repaymentFrequencyType=2, numberOfRepayments=36)]


def ready(minutes=12):
    """A fresh Fineract needs a few minutes to make its tables before it answers."""
    end = time.time() + minutes * 60
    while True:
        try:
            with opener.open(API.split("/api/")[0] + "/actuator/health", timeout=5) as a:
                if a.status == 200:
                    return
        except OSError:
            pass
        if time.time() > end:
            raise SystemExit("Fineract does not answer yet.")
        time.sleep(3)


def setup():
    ready()
    logins = json.loads(FILE.read_text()) if FILE.exists() else {}
    made = 0
    if not FILE.with_name("visitors.key").exists():
        with os.fdopen(os.open(FILE.with_name("visitors.key"), os.O_WRONLY | os.O_CREAT, 0o600), "w") as f:
            f.write(secrets.token_urlsafe(32))
    if "owner" not in logins:
        logins["owner"] = [FIRST[0], password()]; keep(logins)
    if works(FIRST):
        # Every fresh Fineract has the same three users with the same well-known password. That ends here.
        for u in call(FIRST, "GET", "/users"):
            if u["username"] != FIRST[0]:
                new = password(); call(FIRST, "PUT", f"/users/{u['id']}", {"password": new, "repeatPassword": new})
            if u["username"] == "interopUser":
                call(FIRST, "DELETE", f"/users/{u['id']}")
        me = next(u for u in call(FIRST, "GET", "/users") if u["username"] == FIRST[0])
        new = logins["owner"][1]; call(FIRST, "PUT", f"/users/{me['id']}", {"password": new, "repeatPassword": new})
        if works(FIRST):
            raise SystemExit("The well-known first login still works.")
    me = lambda *a: call(tuple(logins["owner"]), *a)

    if me("GET", "/offices/1")["name"] != OFFICE:
        me("PUT", "/offices/1", {"name": OFFICE, "openingDate": "2020-01-01", **D})
    if [c["code"] for c in me("GET", "/currencies")["selectedCurrencyOptions"]] != ["EUR"]:
        me("PUT", "/currencies", {"currencies": ["EUR"]})

    roles, users = {r["name"]: r["id"] for r in me("GET", "/roles")}, {u["username"]: u["id"] for u in me("GET", "/users")}
    for name, (role, may) in ROLES.items():
        rid = roles.get(role) or me("POST", "/roles", {"name": role, "description": f"Made-up {role.lower()} of Example Lending"})["resourceId"]
        me("PUT", f"/roles/{rid}/permissions", {"permissions": {p: True for p in may}})
        if name in logins and works(tuple(logins[name])):
            continue
        user, new = f"example-{name}", password()
        logins[name] = [user, new]; keep(logins); made += 1
        if user in users:
            me("PUT", f"/users/{users[user]}", {"password": new, "repeatPassword": new})
        else:
            me("POST", "/users", {"username": user, "firstname": "Example", "lastname": role, "email": f"{name}@example.com", "officeId": 1, "roles": [rid], "sendPasswordToEmail": False,
                                  "password": new, "repeatPassword": new, "passwordNeverExpires": True})

    products = {p["name"]: p["id"] for p in me("GET", "/loanproducts")}
    for p in PRODUCTS:
        if p["name"] not in products:
            products[p["name"]] = me("POST", "/loanproducts", p)["resourceId"]; made += 1
    who = {c.get("externalId"): c["id"] for c in me("GET", "/clients?limit=200")["pageItems"]}
    for k, n in CUSTOMERS:
        if f"EX-{k}" not in who:
            who[f"EX-{k}"] = me("POST", "/clients", {"officeId": 1, "legalFormId": 2, "fullname": n, "externalId": f"EX-{k}", "active": True, "activationDate": day(220), "submittedOnDate": day(220), **D})["clientId"]; made += 1

    # A loan is made in steps. After an interruption the next run goes on with the step that is missing.
    officer, manager = tuple(logins["officer"]), tuple(logins["manager"])
    there = {l.get("externalId"): l["id"] for l in me("GET", "/loans?limit=200")["pageItems"]}
    for i, (customer, name, amount, ago, state, paid) in enumerate(LOANS, 1):
        p, ref = next(p for p in PRODUCTS if p["name"] == name), f"EX-LOAN-{i}"
        if FILE.with_name("loans-done").exists() and ref in there:
            continue
        lid = there.get(ref)
        if not lid:
            lid = call(officer, "POST", "/loans", {"clientId": who[f"EX-{customer}"], "productId": products[name], "externalId": ref, "principal": amount, "loanType": "individual", "submittedOnDate": day(ago),
                                                   "expectedDisbursementDate": day(ago), **terms(p), **D})["loanId"]; made += 1
        loan = me("GET", f"/loans/{lid}?associations=transactions"); at = loan["status"]["id"]; start = "-".join(f"{x:02d}" for x in loan["timeline"]["submittedOnDate"])
        if at == 100 and state != "asked":
            call(manager, "POST", f"/loans/{lid}?command=approve", {"approvedOnDate": start, "approvedLoanAmount": amount, **D}); at = 200
        if at == 200 and state == "paid out":
            call(manager, "POST", f"/loans/{lid}?command=disburse", {"actualDisbursementDate": start, "transactionAmount": amount, **D}); at = 300
        if at == 300:
            for when, much in paid[sum(1 for t in loan.get("transactions", []) if t["type"]["repayment"]):]:
                call(officer, "POST", f"/loans/{lid}/transactions?command=repayment", {"transactionDate": day(when), "transactionAmount": much, **D})
    # From here on people may work on these loans; they are never touched again.
    FILE.with_name("loans-done").touch()
    print(f"The made-up lender is there. New: {made}." if made else "The made-up lender is there already. Nothing was changed.")


def keep(logins):
    new = FILE.with_name(FILE.name + ".new")
    with os.fdopen(os.open(new, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
        json.dump(logins, f, indent=1)
    os.replace(new, FILE)


def renew():
    logins = json.loads(FILE.read_text())
    owner, (user, _), new = tuple(logins["owner"]), logins["visitor"], password()
    number = next(u["id"] for u in call(owner, "GET", "/users") if u["username"] == user)
    logins["visitor"] = [user, new]; keep(logins)
    call(owner, "PUT", f"/users/{number}", {"password": new, "repeatPassword": new})


class NotAllowed(Exception):
    """A refusal that the visitor may read."""


def hidden(what, text):
    """The same text always gives the same letters, and without the key on this server nobody gets from the letters to the text."""
    return hmac.new(b"visitors " + FILE.with_name("visitors.key").read_bytes(), f"{what} {text}".encode(), hashlib.sha256).hexdigest()


def visitor_name(mail):
    """Every login may read the list of users, and Fineract keeps the name of a removed user for ever. So a visitor's mail
    address never goes into Fineract: the account has a name like this, and door.py puts it in the place of the address at sign-in."""
    return "visitor-" + hidden("name", mail.strip().lower())[:12]


def visitor_word(mail, password):
    """What Fineract gets as password, always as it wants them: never twice the same character in a row."""
    h = hidden("word", mail.strip().lower() + " " + password)
    return "Ex-" + "".join(("abcdefghijkmnpqr" if n % 2 else "23456789ABCDEFGH")[int(c, 16)] for n, c in enumerate(h[:40]))


def visitor_account(mail, password, until):
    """An account of a visitor's own, for door.py."""
    owner, name, word = tuple(json.loads(FILE.read_text())["owner"]), visitor_name(mail), visitor_word(mail, password)
    number = next((u["id"] for u in call(owner, "GET", "/users") if u["username"] == name), None)
    try:
        if number is None:
            role = next(r["id"] for r in call(owner, "GET", "/roles") if r["name"] == ROLES["visitor"][0])
            return call(owner, "POST", "/users", {"username": name, "firstname": "Visitor", "lastname": "Only looking", "email": f"{name}@example.com", "officeId": 1, "roles": [role],
                                                  "sendPasswordToEmail": False, "password": word, "repeatPassword": word, "passwordNeverExpires": True})["resourceId"]
        if not works((name, word)):
            call(owner, "PUT", f"/users/{number}", {"password": word, "repeatPassword": word})
        return number
    except Refused as e:
        if number is not None and e.status in (400, 403):  # Fineract remembers the last passwords of a login
            raise NotAllowed("Choose a password that you did not use here before.")
        raise


def visitor_tidy(known, now, days):
    """Removes the visitors' accounts that have ended. One whose end is not known gets a new one."""
    owner, left = tuple(json.loads(FILE.read_text())["owner"]), {}
    for u in call(owner, "GET", "/users"):
        if u["username"].startswith("visitor-"):
            end = known.get(str(u["id"]), now + days * 86400)
            if end <= now:
                call(owner, "DELETE", f"/users/{u['id']}")
            else:
                left[u["id"]] = end
    return left


def visitor_sign_in(asked):
    """What a visitor types at sign-in, as Fineract knows it. Anything without a mail address stays as it is."""
    if isinstance(asked.get("username"), str) and "@" in asked["username"] and isinstance(asked.get("password"), str):
        return {**asked, "username": visitor_name(asked["username"]), "password": visitor_word(asked["username"], asked["password"])}
    return asked


def check(web):
    """Through the web address, as a visitor comes in. None of these tries does harm if it is not stopped."""
    user, word = json.loads(FILE.read_text())["visitor"]

    def ask(method, path, body=None):
        # The password goes in through stdin, so it never stands in the list of running programs.
        more = [] if body is None else ["-H", "content-type: application/json", "--data", json.dumps(body)]
        out = subprocess.run(["curl", "-sS", "-m", "30", "--resolve", f"{web}:443:127.0.0.1", *os.environ.get("CURL_MORE", "").split(), "-K", "-", "-w", "\n%{http_code}", "-X", method,
                              "-H", "Fineract-Platform-TenantId: default", *more, f"https://{web}/fineract-provider/api/v1{path}"],
                             input=f'user = "{user}:{word}"\n', capture_output=True, text=True).stdout
        text, code = out.rsplit("\n", 1)
        return int(code), text
    code, text = ask("GET", "/clients")
    if code == 0:
        raise SystemExit("The visitors' login could not be tried yet: the web address does not answer.")
    if code != 200:
        raise SystemExit(f"The visitors' login cannot look: {code}.")
    seen, users = json.loads(text)["totalFilteredRecords"], json.loads(ask("GET", "/users")[1])
    number = next(u["id"] for u in users if u["username"] == user)
    tries = {"change its own login": ("PUT", f"/users/{number}", {"firstname": "Example"}), "make a customer": ("POST", "/clients", {}),
             "approve a loan": ("POST", "/loans/0?command=approve", {}), "remove a customer": ("DELETE", "/clients/0", None)}
    went = [what for what, t in tries.items() if "for looking around only" not in ask(*t)[1]]
    if went:
        raise SystemExit(f"CAREFUL: the visitors' login was not stopped when it tried to {' and to '.join(went)}.")
    print(f"The visitors' login sees {seen} customers and can change nothing.")


def lock(key, who):
    """One line for each of these logins, locked with somebody's public key: only they can open it."""
    logins = json.loads(open(FILE).read())
    for name in who:
        text = json.dumps({"name": logins[name][0], "password": logins[name][1]}).encode()
        locked = subprocess.run(["openssl", "pkeyutl", "-encrypt", "-pubin", "-inkey", key, "-pkeyopt", "rsa_padding_mode:oaep", "-pkeyopt", "rsa_oaep_md:sha256"], input=text, capture_output=True, check=True).stdout
        print(name, base64.b64encode(locked).decode())


if __name__ == "__main__":
    what = sys.argv[1] if len(sys.argv) > 1 else ""
    if what == "setup": setup()
    elif what == "logins": print("\n".join(f"{k:8} {v[0]:16} {v[1]}" for k, v in json.loads(FILE.read_text()).items()))
    elif what == "visitor": print("Name:     %s\nPassword: %s" % tuple(json.loads(FILE.read_text())["visitor"]))
    elif what == "renew": renew()
    elif what == "check" and len(sys.argv) == 3: check(sys.argv[2])
    elif what == "lock-visitor" and len(sys.argv) == 3:
        if not works(tuple(json.loads(FILE.read_text())["visitor"])): raise SystemExit("The visitors' login does not work.")
        lock(sys.argv[2], ("visitor",))
    elif what == "lock" and len(sys.argv) == 3: lock(sys.argv[2], ("officer", "manager", "shop"))  # never the owner, nor the visitors
    else: raise SystemExit(__doc__)
