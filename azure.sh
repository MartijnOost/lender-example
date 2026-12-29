#!/bin/bash
# A made-up lender on Fineract, on one server on Microsoft Azure. Run it in Azure's Cloud Shell (Bash).
#
#   bash azure.sh start       makes the server ($38 to $42 a month, list price before VAT), or brings an older one up to
#                             date. Run it again and nothing is made twice.
#   bash azure.sh ready       says what the server did last
#   bash azure.sh logins      shows the logins in this window only
#   bash azure.sh visitor     shows the login for visitors, who may only look
#   bash azure.sh visitor new   gives it a new password; the old one stops at once
#   bash azure.sh update      gives the server the newest server.sh
#   bash azure.sh restart     restarts the server; away for a few minutes
#   bash azure.sh renew       makes a new login for visitors and shows it nowhere; the mail service hands it out
#   bash azure.sh access      lets the job in .github/workflows/server.yml do update, restart and renew, and nothing else.
#                             Once; "access off" ends it
#   bash azure.sh remove      takes everything away, so nothing costs money any more
#
# update, restart, renew and ready need no Cloud Shell: the job "Server" on GitHub does them.
# From the internet only the web address is open, with Fineract's own sign-in in front. There is no way in with SSH; what
# this script asks of the server goes through Azure itself. A change to what the server does is a merge in this
# repository; the server looks every minute.
set -euo pipefail
cd "$(dirname "$0")"
NAME=lender-example WEB=lender.transformaitive.com
az account show -o none 2>/dev/null || { echo "Azure does not know you here. Open https://shell.azure.com, choose Bash, and try again."; exit 1; }

# Cloud Shell can open in another subscription than the one the lender is in. So look in all of them, the open one first.
# The choice holds for this script only; what Cloud Shell itself has open stays as it is.
SUB_ID='' SUB=''
az() { if [ -n "$SUB_ID" ] && [ "$1" != account ]; then command az "$@" --subscription "$SUB_ID"; else command az "$@"; fi; }
find_lender() {
  local all id name there unknown=''
  all=$(az account list --query "sort_by([?state=='Enabled'], &to_string(!isDefault))[].[id, name]" -o tsv) || { echo "Azure did not say which subscriptions you have. Try again."; exit 1; }
  while IFS=$'\t' read -r id name; do
    [ -n "$id" ] || continue
    there=$(command az group exists -n $NAME --subscription "$id" </dev/null 2>/dev/null) || there=unknown
    case $there in
      true) SUB_ID=$id SUB=$name; return ;;
      false) ;;
      *) unknown="$unknown '$name'" ;;
    esac
  done <<<"$all"
  if [ -n "$unknown" ]; then echo "The lender was not found, and Azure gave no answer for:$unknown. Nothing was done. Try again."; exit 1; fi
}
case "${1:-}" in
start)
  find_lender
  if [ -z "$SUB_ID" ]; then
    # A second server would cost money for nothing.
    if curl -fsS -m 10 https://$WEB/_status.txt >/dev/null 2>&1; then
      echo "https://$WEB already runs, but not in a subscription that this sign-in can see. No second server was made."; exit 1
    fi
    SUB_ID=$(az account show --query id -o tsv) SUB=$(az account show --query name -o tsv)
  fi ;;
logins|visitor|update|restart|renew|access)
  find_lender
  [ -n "$SUB_ID" ] || { echo "The lender is in none of the subscriptions that this sign-in can see."; exit 1; } ;;
remove)
  find_lender
  [ -n "$SUB_ID" ] || { echo "There is nothing to remove in the subscriptions that this sign-in can see."; exit 0; } ;;
esac
# Everything stands in one group, so it can go in one go.
ip() { az network public-ip show -g $NAME -n $NAME --query ipAddress -o tsv; }
AT=/opt/lender-example/repo/lender.py
# Azure says "gone well" also when the command on the server failed, so the command itself says when it did it.
new_visitor() { on_server "rm -f /opt/lender-example/public/_visitor.txt; python3 -B $AT renew && echo RENEWED; systemctl start lender-update.service"; }
update_server() {
  local told; told=$(on_server "$(cat server.sh; echo; echo echo UP TO DATE)") || return 1
  grep '^UP TO DATE' <<<"$told" || { tail -5 <<<"$told"; echo "The server did not get through server.sh."; return 1; }
}
on_server() { az vm run-command invoke -g $NAME -n $NAME --command-id RunShellScript --scripts "$1" --query 'value[0].message' -o tsv; }

case "${1:-}" in
start)
  echo "Subscription: $SUB"
  # Only a clear answer that there is no server leads to making one.
  GROUP=$(az group exists -n $NAME)
  if [ "$GROUP" = true ]; then HAVE=$(az vm list -g $NAME --query "[?name=='$NAME'].name" -o tsv); else HAVE=; fi
  if [ -z "$HAVE" ]; then
    for part in Microsoft.Compute Microsoft.Network Microsoft.Storage; do
      [ "$(az provider show -n $part --query registrationState -o tsv)" = Registered ] || { echo "Switching on $part..."; az provider register -n $part --wait; }
    done
    # A new subscription may not use every server in every place: Azure can close a size there, or give no room for its
    # family (a "quota" of 0; more can be asked for under Quotas in the portal). Belgium first, then other places in the
    # EU, without West Europe, which takes no new customers. All three sizes have 2 processors and 4 GB.
    PLACE=
    for place in belgiumcentral francecentral germanywestcentral northeurope swedencentral italynorth spaincentral polandcentral; do
      room=$(az vm list-usage -l $place --query '[].[name.value, limit, currentValue]' -o tsv 2>/dev/null || true)
      free() { awk -F'\t' -v f="$1" 'tolower($1) == tolower(f) {print $2 - $3; there = 1} END {if (!there) print 0}' <<<"$room"; }
      for try in Standard_B2als_v2:standardBasv2Family Standard_B2ls_v2:standardBsv2Family Standard_B2s:standardBSFamily; do
        size=${try%:*} family=${try#*:}
        if [ "$(free cores)" -lt 2 ] || [ "$(free $family)" -lt 2 ]; then echo "$place: no room for $size"; continue; fi
        may=$(az vm list-skus -l $place --size $size --all --query "[?name=='$size' && resourceType=='virtualMachines'] | [0].length(restrictions[?type=='Location'])" -o tsv 2>/dev/null || true)
        if [ "$may" = 0 ]; then PLACE=$place SIZE=$size; break 2; fi
        echo "$place: $size is closed for this subscription"
      done
    done
    if [ -z "$PLACE" ]; then
      echo "Azure gives this subscription no small server in any of these places. No server was made."
      echo "Kinds of server it does have room for (kind, processors):"
      for place in belgiumcentral germanywestcentral northeurope; do
        echo "$place:"; az vm list-usage -l $place --query '[].[name.value, limit]' -o tsv 2>/dev/null | awk -F'\t' '$1 ~ /Family$/ && $2 >= 2 {print "  " $1, $2}' | head -15
      done
      exit 1
    fi
    echo "Making the server: $SIZE in $PLACE. This takes a few minutes."
    [ "$(az group exists -n $NAME)" = true ] || az group create -n $NAME -l $PLACE -o none
    # What an earlier try left in another place cannot be used here. There is no server, so nothing hangs on it.
    old=$(az network public-ip show -g $NAME -n $NAME --query location -o tsv 2>/dev/null || true)
    if [ -n "$old" ] && [ "$old" != $PLACE ]; then
      az network public-ip delete -g $NAME -n $NAME
      az network nsg delete -g $NAME -n $NAME
    fi
    az network nsg create -g $NAME -n $NAME -l $PLACE -o none
    az network nsg rule create -g $NAME --nsg-name $NAME -n web --priority 100 --direction Inbound --access Allow --protocol Tcp --source-address-prefixes Internet --destination-port-ranges 80 443 -o none
    az network public-ip create -g $NAME -n $NAME -l $PLACE --sku Standard --allocation-method Static --version IPv4 --only-show-errors -o none
    # The key is made because Azure asks for one. No door is open in which it fits.
    az vm create -g $NAME -n $NAME -l $PLACE --size $SIZE --image Ubuntu2404 --admin-username example --generate-ssh-keys \
      --nsg $NAME --public-ip-address $NAME --storage-sku StandardSSD_LRS --custom-data server.sh --only-show-errors -o none
  else
    echo "The server is there. It gets the newest server.sh."
    update_server
  fi
  echo; echo "Done. The server's address is $(ip). $WEB has to point to it."
  ;;
ready)
  curl -fsS -m 10 https://$WEB/_status.txt 2>/dev/null || {
    find_lender
    [ -n "$SUB_ID" ] || { echo "The lender is in none of the subscriptions that this sign-in can see."; exit 1; }
    on_server "tail -n 8 /opt/lender-example/public/_status.txt || tail -n 5 /var/log/cloud-init-output.log"
  }
  ;;
logins)
  on_server "python3 -B /opt/lender-example/repo/lender.py logins"
  ;;
visitor)
  echo "Asking the server. This takes about a minute. Send this to who asked for it: https://$WEB"
  if [ "${2:-}" = new ]; then new_visitor >/dev/null; fi
  on_server "python3 -B $AT visitor"
  ;;
update)
  update_server
  ;;
restart)
  az vm restart -g $NAME -n $NAME -o none
  echo "The server was restarted."
  ;;
renew)
  # What the server answers is not shown: the job's log on GitHub is for anyone.
  if new_visitor 2>/dev/null | grep -q '^RENEWED'; then echo "The visitors have a new login. The old one stopped. The server tries it and then hands it to the mail service."
  else echo "The visitors' login could not be renewed."; exit 1; fi
  ;;
access)
  # No key and no password: Azure believes GitHub's own statement of which repository and branch is asking. The identity
  # stands in the lender's own group and has rights on nothing else, so it goes when the lender goes.
  JOB=$NAME-job ROLE='The job Server of lender-example'
  if [ "${2:-}" = off ]; then az identity delete -g $NAME -n $JOB; echo "Ended. The job on GitHub can do nothing here any more."; exit 0; fi
  [ "$(az provider show -n Microsoft.ManagedIdentity --query registrationState -o tsv)" = Registered ] || az provider register -n Microsoft.ManagedIdentity --wait
  PLACE=$(az vm show -g $NAME -n $NAME --query location -o tsv) GROUP=/subscriptions/$SUB_ID/resourceGroups/$NAME
  az identity create -g $NAME -n $JOB -l "$PLACE" -o none
  az identity federated-credential create -g $NAME --identity-name $JOB -n github-main --issuer https://token.actions.githubusercontent.com \
    --subject 'repo:MartijnOost@4488837/lender-example@1514145400:ref:refs/heads/main' --audiences api://AzureADTokenExchange -o none
  # On this one server: look, run what this script asks, restart. Not make, change or remove it.
  if [ "$(az role definition list --name "$ROLE" --custom-role-only --scope "$GROUP" --query 'length(@)' -o tsv)" = 0 ]; then
    az role definition create -o none --role-definition "{\"Name\": \"$ROLE\", \"Description\": \"See, restart and ask the lender's server\", \"AssignableScopes\": [\"$GROUP\"],
      \"Actions\": [\"Microsoft.Resources/subscriptions/resourceGroups/read\", \"Microsoft.Compute/virtualMachines/read\", \"Microsoft.Compute/virtualMachines/instanceView/read\",
        \"Microsoft.Compute/virtualMachines/runCommand/action\", \"Microsoft.Compute/virtualMachines/restart/action\"]}"
  fi
  WHO=$(az identity show -g $NAME -n $JOB --query principalId -o tsv)
  # Azure needs a moment before it knows a new identity and a new role everywhere.
  for try in 1 2 3 4 5 6; do
    az role assignment create --assignee-object-id "$WHO" --assignee-principal-type ServicePrincipal --role "$ROLE" --scope "$GROUP" -o none && break
    [ $try -lt 6 ] || { echo "The rights could not be given. Run this again."; exit 1; }
    sleep 20
  done
  echo; echo "Done. For .github/workflows/server.yml, and no secret:"
  az identity show -g $NAME -n $JOB --query '{CLIENT:clientId, TENANT:tenantId}' -o json
  ;;
remove)
  az resource list -g $NAME --query '[].{name:name, type:type}' -o table
  read -rp "This removes all of this, and everything on it, from $SUB. Type yes: " yes
  [ "$yes" = yes ] || { echo "Nothing was removed."; exit 0; }
  az group delete -n $NAME --yes
  echo "Removed. $WEB still points to the old address: take that away too."
  ;;
*) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//' ;;
esac
