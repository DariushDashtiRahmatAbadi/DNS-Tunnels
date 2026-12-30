# MasterDnsVPN, next to the SlipGate tunnels. Sourced by entrypoint.sh after the SlipGate links are made.
# The DNS router hands it the queries of its own subdomain.
MD_ON=$(printf '%s' "${MASTERDNS:-yes}" | tr '[:upper:]' '[:lower:]')
case $MD_ON in
    no|off|false|0) MD_ON="" ;;
    yes|on|true|1) MD_ON=1 ;;
    *) die "MASTERDNS is '$MD_ON'. Use yes or no." ;;
esac
if [ -n "$MD_ON" ]; then
    MD_DOMAIN=$(clean_domain "${MASTERDNS_DOMAIN:-m.$DOMAIN}")
    valid_domain "$MD_DOMAIN" || die "MASTERDNS_DOMAIN is not a domain name."
    MD_METHOD=${MASTERDNS_ENCRYPTION:-2}
    case $MD_METHOD in 2|5) len=32 ;; 3) len=16 ;; 4) len=24 ;; *) die "MASTERDNS_ENCRYPTION: 2 (ChaCha20), 3, 4 or 5 (AES-GCM)." ;; esac
    MD_DIR=$DATA/masterdns
    mkdir -p "$MD_DIR"
    # the key is made once and kept on the volume, so clients stay valid across deploys
    if [ "$(tr -d '[:space:]' 2>/dev/null < "$MD_DIR/encrypt_key.txt" | wc -c)" != "$len" ]; then
        head -c 64 /dev/urandom | od -An -tx1 | tr -d ' \n' | cut -c1-"$len" > "$MD_DIR/encrypt_key.txt"
    fi
    MD_KEY=$(tr -d '[:space:]' < "$MD_DIR/encrypt_key.txt")
    sed -e "s|^DOMAIN = .*|DOMAIN = [\"$MD_DOMAIN\"]|" -e 's|^UDP_HOST = .*|UDP_HOST = "127.0.0.1"|' \
        -e 's|^UDP_PORT = .*|UDP_PORT = 5320|' -e "s|^DATA_ENCRYPTION_METHOD = .*|DATA_ENCRYPTION_METHOD = $MD_METHOD|" \
        -e "s|^ENCRYPTION_KEY_FILE = .*|ENCRYPTION_KEY_FILE = \"$MD_DIR/encrypt_key.txt\"|" \
        /usr/local/share/dns-tunnels/masterdns-server.toml > "$MD_DIR/server_config.toml"
    sed -e "s|^DOMAINS = .*|DOMAINS = [\"$MD_DOMAIN\"]|" -e "s|^DATA_ENCRYPTION_METHOD = .*|DATA_ENCRYPTION_METHOD = $MD_METHOD|" \
        -e "s|^ENCRYPTION_KEY = .*|ENCRYPTION_KEY = \"$MD_KEY\"|" \
        /usr/local/share/dns-tunnels/masterdns-client.toml > "$MD_DIR/client_config.toml"
    chgrp -R sgrun "$MD_DIR" && chmod 750 "$MD_DIR" && chmod 640 "$MD_DIR"/*
    # Only the router reads this entry: added after the SlipNet links, which know nothing of it.
    entry="{\"tag\": \"masterdns\", \"transport\": \"dnstt\", \"backend\": \"socks\", \"domain\": \"$MD_DOMAIN\", \"port\": 5320, \"enabled\": true, \"dnstt\": {\"public_key\": \"\"}}"
    sed -i "s|^  \"tunnels\": \[|&$entry${tunnels:+, }|" "$CONF/config.json"
    commands+=("$UNPRIV masterdnsvpn-server -config $MD_DIR/server_config.toml")
    [[ " ${commands[*]} " == *"slipgate dnsrouter serve"* ]] || commands+=("slipgate dnsrouter serve")
    say "DNS record for MasterDnsVPN:  NS  $MD_DOMAIN -> ns.$DOMAIN"
    say "MasterDnsVPN client: domain $MD_DOMAIN, encryption method $MD_METHOD, key $MD_KEY  (full file: masterdns-info)"
fi
