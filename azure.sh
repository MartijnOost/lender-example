#!/bin/bash
# A made-up lender on Fineract, on one server on Microsoft Azure. Run it in Azure's Cloud Shell (Bash).
#
#   bash azure.sh start       makes the server (about $38 a month, list price before VAT), or brings an older one up to
#                             date. Run it again and nothing is made twice.
#   bash azure.sh ready       says what the server did last
#   bash azure.sh logins      shows the logins in this window only
#   bash azure.sh remove      takes everything away, so nothing costs money any more
#
# From the internet only the web address is open, with Fineract's own sign-in in front. There is no way in with SSH; what
# this script asks of the server goes through Azure itself. A change to what the server does is a merge in this
# repository; the server looks every minute.
set -euo pipefail
cd "$(dirname "$0")"
NAME=lender-example WEB=lender.transformaitive.com
SUB=$(az account show --query name -o tsv 2>/dev/null) || { echo "Azure does not know you here. Open https://shell.azure.com, choose Bash, and try again."; exit 1; }
# Everything stands in one group, so it can go in one go.
ip() { az network public-ip show -g $NAME -n $NAME --query ipAddress -o tsv; }
on_server() { az vm run-command invoke -g $NAME -n $NAME --command-id RunShellScript --scripts "$1" --query 'value[0].message' -o tsv; }

case "${1:-}" in
start)
  echo "Subscription: $SUB"
  if ! az vm show -g $NAME -n $NAME -o none 2>/dev/null; then
    for part in Microsoft.Compute Microsoft.Network Microsoft.Storage; do
      [ "$(az provider show -n $part --query registrationState -o tsv)" = Registered ] || { echo "Switching on $part..."; az provider register -n $part --wait; }
    done
    # A new subscription may not use every server in every place. Belgium first, then its neighbours.
    PLACE=
    if [ "$(az group exists -n $NAME)" = true ]; then PLACES=$(az group show -n $NAME --query location -o tsv); else PLACES="belgiumcentral westeurope francecentral germanywestcentral northeurope"; fi
    for place in $PLACES; do
      for size in Standard_B2als_v2 Standard_B2s; do
        echo "Asking whether $size may be used in $place..."
        may=$(az vm list-skus -l "$place" --size $size --all --query "[?name=='$size' && resourceType=='virtualMachines'] | [0].length(restrictions[?type=='Location'])" -o tsv 2>/dev/null || true)
        if [ "$may" = 0 ]; then PLACE=$place SIZE=$size; break 2; fi
      done
    done
    [ -n "$PLACE" ] || { echo "Azure does not let this subscription make a small server in these places. Nothing was made that costs money."; exit 1; }
    echo "Making the server: $SIZE in $PLACE. This takes a few minutes."
    az group create -n $NAME -l "$PLACE" -o none
    az network nsg create -g $NAME -n $NAME -o none
    az network nsg rule create -g $NAME --nsg-name $NAME -n web --priority 100 --direction Inbound --access Allow --protocol Tcp --source-address-prefixes Internet --destination-port-ranges 80 443 -o none
    az network public-ip create -g $NAME -n $NAME --sku Standard --allocation-method Static --version IPv4 -o none
    # The key is made because Azure asks for one. No door is open in which it fits.
    az vm create -g $NAME -n $NAME --size "$SIZE" --image Ubuntu2404 --admin-username example --generate-ssh-keys \
      --nsg $NAME --public-ip-address $NAME --storage-sku StandardSSD_LRS --custom-data server.sh -o none
  else
    echo "The server is there. It gets the newest server.sh."
    on_server @server.sh | tail -5
  fi
  echo; echo "Done. The server's address is $(ip). $WEB has to point to it."
  ;;
ready)
  curl -fsS -m 10 https://$WEB/_status.txt 2>/dev/null || on_server "tail -n 8 /opt/lender-example/public/_status.txt || tail -n 5 /var/log/cloud-init-output.log"
  ;;
logins)
  on_server "python3 -B /opt/lender-example/repo/lender.py logins"
  ;;
remove)
  [ "$(az group exists -n $NAME)" = true ] || { echo "There is nothing to remove."; exit 0; }
  az resource list -g $NAME --query '[].{name:name, type:type}' -o table
  read -rp "This removes all of this, and everything on it, from $SUB. Type yes: " yes
  [ "$yes" = yes ] || { echo "Nothing was removed."; exit 0; }
  az group delete -n $NAME --yes
  echo "Removed. $WEB still points to the old address: take that away too."
  ;;
*) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//' ;;
esac
